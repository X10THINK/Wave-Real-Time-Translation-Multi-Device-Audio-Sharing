package com.x10think.wave

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.res.Configuration
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings

/** User-visible foreground lifecycle for Audio Share and basic Live Translation status. */
class MeshForegroundService : Service() {
    companion object {
        const val ACTION_STOP = "com.x10think.wave.STOP_MESH"
        const val ACTION_TOGGLE_AUDIO = "com.x10think.wave.TOGGLE_SHARED_AUDIO"
        const val ACTION_TOGGLE_MIC = "com.x10think.wave.TOGGLE_SHARED_MIC"
        const val ACTION_SHOW_OVERLAY = "com.x10think.wave.SHOW_FLOATING_CONTROLS"
        const val ACTION_HIDE_OVERLAY = "com.x10think.wave.HIDE_FLOATING_CONTROLS"
        const val ACTION_SET_VOLUME = "com.x10think.wave.SET_RECEIVER_VOLUME"
        private const val CHANNEL_AUDIO = "wave_audio_share"
        private const val CHANNEL_TRANSLATION = "wave_live_translation"
        private const val NOTIFICATION_AUDIO_ID = 4902
        private const val NOTIFICATION_TRANSLATION_ID = 4903
        @Volatile var instance: MeshForegroundService? = null
            private set
    }

    private var projectionEnabled = false
    private var sessionHost = false
    private var microphoneEnabled = false
    private val lifecycleHandler = Handler(Looper.getMainLooper())
    private var startupGraceDeadlineMs = 0L
    private var cleanupStarted = false
    private var overlay: WaveFloatingOverlayController? = null
    private var externalMediaSession: android.media.session.MediaSession? = null
    private var lastNotificationId = NOTIFICATION_AUDIO_ID

    private val startupExpiry = Runnable {
        if (activeState().isEmpty() && SystemClock.elapsedRealtime() >= startupGraceDeadlineMs) {
            finishWithoutActiveSession()
        }
    }
    private val stateObserver: (Map<String, Any?>) -> Unit = {
        lifecycleHandler.post {
            onRuntimeStateChanged()
            updateFloatingOverlayIfVisible()
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
        createChannels()
        overlay = WaveFloatingOverlayController(this, ::handleOverlayAction)
        MeshRuntime.get(this)
        LanRuntime.get(this)
        startupGraceDeadlineMs = SystemClock.elapsedRealtime() + 8_000L
        MeshRuntime.observe(stateObserver)
        LanRuntime.observe(stateObserver)
    }

    private fun createChannels() {
        if (Build.VERSION.SDK_INT < 26) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.createNotificationChannel(NotificationChannel(
            CHANNEL_AUDIO, "WAVE Audio Share", NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = "Ongoing WAVE Audio Share room controls"
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            setShowBadge(false)
        })
        manager.createNotificationChannel(NotificationChannel(
            CHANNEL_TRANSLATION, "WAVE Live Translation", NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = "Basic status for an active WAVE Live Translation room"
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            setShowBadge(false)
        })
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                cleanupStarted = true
                startupGraceDeadlineMs = 0L
                lifecycleHandler.removeCallbacks(startupExpiry)
                overlay?.hide()
                stopService(Intent(this, WaveTranslationOverlayService::class.java))
                MeshRuntime.get(this).stop()
                LanRuntime.get(this).leaveRoom()
                startService(Intent(this, WaveMediaService::class.java).setAction(WaveMediaService.STOP))
                releaseExternalMediaSession()
                getSharedPreferences("wave_active_session", Context.MODE_PRIVATE).edit().clear().apply()
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_TOGGLE_AUDIO -> {
                if (activeState().isEmpty()) {
                    finishWithoutActiveSession()
                    return START_NOT_STICKY
                }
                toggleSharedAudio()
                promoteForeground()
                updateFloatingOverlayIfVisible()
                return START_NOT_STICKY
            }
            ACTION_TOGGLE_MIC -> {
                if (RoomCallHold.held) return START_NOT_STICKY
                try {
                    if (microphoneEnabled) disableMicrophone() else enableHostMicrophone()
                } catch (_: Exception) {
                    // If permission is absent, leave the room running and keep the notification.
                }
                updateNotification()
                updateFloatingOverlayIfVisible()
                return START_NOT_STICKY
            }
            ACTION_SET_VOLUME -> {
                val value = intent.getIntExtra("volume", 80).coerceIn(0, 100) / 100.0
                setReceiverVolume(value)
                updateFloatingOverlayIfVisible()
                return START_NOT_STICKY
            }
            ACTION_SHOW_OVERLAY -> {
                showAudioOverlay()
                return START_NOT_STICKY
            }
            ACTION_HIDE_OVERLAY -> {
                overlay?.hideForForeground()
                return START_NOT_STICKY
            }
        }
        sessionHost = intent?.getBooleanExtra("host", false) == true
        cleanupStarted = false
        startupGraceDeadlineMs = SystemClock.elapsedRealtime() + 8_000L
        lifecycleHandler.removeCallbacks(startupExpiry)
        lifecycleHandler.postDelayed(startupExpiry, 8_000L)
        promoteForeground()
        return START_NOT_STICKY
    }

    private fun activeState(): Map<String, Any?> {
        val mesh = MeshRuntime.get(this)
        val lan = LanRuntime.get(this)
        return when {
            mesh.isRunning() -> mesh.state()
            lan.isRunning() -> lan.state()
            else -> emptyMap()
        }
    }

    private fun activeMode(): String = getSharedPreferences("wave_active_session", MODE_PRIVATE)
        .getString("mode", "wifi") ?: "wifi"

    private fun activeFeature(): String = getSharedPreferences("wave_active_session", MODE_PRIVATE)
        .getString("feature", "audio") ?: "audio"

    private fun notificationId(): Int = if (activeFeature() == "translation")
        NOTIFICATION_TRANSLATION_ID else NOTIFICATION_AUDIO_ID

    private fun toggleSharedAudio() {
        if (RoomCallHold.held) return
        val state = activeState()
        if (state.isEmpty()) return
        val host = state["host"] == true
        val enabled = state["playbackEnabled"] != false
        val volume = (state["volume"] as? Number)?.toDouble()?.coerceIn(0.0, 1.0) ?: 0.8
        val mode = activeMode()
        if (host) {
            val internalMedia = state["captureSource"]?.toString() == "internalMedia"
            if (internalMedia) {
                val currentlyPlaying = WaveMediaService.instance?.player?.isPlaying == true
                if (currentlyPlaying) startService(Intent(this, WaveMediaService::class.java).setAction(WaveMediaService.PAUSE))
                else startService(Intent(this, WaveMediaService::class.java).setAction(WaveMediaService.PLAY))
                if (mode == "bluetooth") MeshRuntime.get(this).setGlobalPlaybackState(!currentlyPlaying)
                else LanRuntime.get(this).setGlobalPlaybackState(!currentlyPlaying)
            } else {
                if (mode == "bluetooth") MeshRuntime.get(this).setGlobalPlaybackState(!enabled)
                else LanRuntime.get(this).setGlobalPlaybackState(!enabled)
            }
        } else {
            if (mode == "bluetooth") MeshRuntime.get(this).setPlayback(!enabled, volume)
            else LanRuntime.get(this).setPlayback(!enabled, volume)
        }
    }

    private fun setReceiverVolume(value: Double) {
        if (RoomCallHold.held) return
        val state = activeState()
        if (state.isEmpty() || state["host"] == true) return
        val playing = state["playbackEnabled"] != false
        if (activeMode() == "bluetooth") MeshRuntime.get(this).setPlayback(playing, value)
        else LanRuntime.get(this).setPlayback(playing, value)
    }

    private fun handleOverlayAction(action: String, value: Int) {
        when (action) {
            "toggle_mic" -> startService(Intent(this, MeshForegroundService::class.java).setAction(ACTION_TOGGLE_MIC))
            "toggle_audio" -> startService(Intent(this, MeshForegroundService::class.java).setAction(ACTION_TOGGLE_AUDIO))
            "receiver_volume" -> startService(Intent(this, MeshForegroundService::class.java)
                .setAction(ACTION_SET_VOLUME).putExtra("volume", value))
            "open_devices" -> openActivity("session")
            "stop_session" -> startService(Intent(this, MeshForegroundService::class.java).setAction(ACTION_STOP))
            "call_toggle_mute" -> openCallAction("toggleMute")
            "call_toggle_speaker" -> openCallAction("toggleSpeaker")
            "call_end" -> openCallAction("end")
        }
    }

    private fun openActivity(action: String) {
        val intent = Intent(this, MainActivity::class.java).apply {
            putExtra("wave_open_session_controls", action == "session")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        try { startActivity(intent) } catch (_: Exception) {}
    }

    private fun openCallAction(action: String) {
        val prefs = getSharedPreferences("wave_active_call", MODE_PRIVATE)
        val callId = prefs.getString("callId", "").orEmpty()
        if (callId.isBlank()) return
        val intent = Intent(this, MainActivity::class.java).apply {
            putExtra("wave_call_id", callId)
            putExtra("wave_call_action", action)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        try { startActivity(intent) } catch (_: Exception) {}
    }

    private fun showAudioOverlay() {
        if (activeFeature() != "audio" || activeState().isEmpty() || !Settings.canDrawOverlays(this)) return
        val state = activeState()
        val room = (state["sessionName"] ?: getSharedPreferences("wave_active_session", MODE_PRIVATE)
            .getString("sessionName", "WAVE Room")).toString()
        overlay?.showAudio(state, activeMode(), room, microphoneEnabled)
    }

    private fun updateFloatingOverlayIfVisible() {
        if (activeFeature() == "audio" && activeState().isNotEmpty() && overlay != null) {
            // Re-render only when an overlay is currently attached.
            if (overlayVisible()) showAudioOverlay()
        }
    }

    private fun overlayVisible(): Boolean {
        val prefs = getSharedPreferences("wave_floating_controls", MODE_PRIVATE)
        return overlay != null && prefs.getBoolean("visible", false) && prefs.getString("activeFeature", "") == "audio"
    }

    /** A Host can enable its microphone only after Android has granted RECORD_AUDIO. */
    @Synchronized fun enableHostMicrophone() {
        check(!RoomCallHold.held) { "Room paused for WAVE Call" }
        check(checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
            "Open WAVE and grant microphone permission before speaking"
        }
        sessionHost = true
        microphoneEnabled = true
        promoteForeground()
    }

    @Synchronized fun enableTranslationMicrophone() {
        check(!RoomCallHold.held) { "Room paused for WAVE Call" }
        check(checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
            "Open WAVE and grant microphone permission before speaking"
        }
        microphoneEnabled = true
        promoteForeground()
    }

    @Synchronized fun disableMicrophone() {
        microphoneEnabled = false
        if (MeshRuntime.get(this).isRunning() || LanRuntime.get(this).isRunning()) promoteForeground()
    }

    /** Called on UI thread after MediaProjection consent and BEFORE getMediaProjection(). */
    @Synchronized fun enableMediaProjection() {
        sessionHost = (LanRuntime.get(this).state()["host"] == true && LanRuntime.get(this).isRunning()) ||
            (MeshRuntime.get(this).state()["host"] == true && MeshRuntime.get(this).isRunning())
        check(sessionHost) { "Only the Host may begin media capture" }
        projectionEnabled = true
        promoteForeground()
    }

    @Synchronized private fun promoteForeground() {
        val id = notificationId()
        if (lastNotificationId != id) {
            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(lastNotificationId)
            lastNotificationId = id
        }
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val source = activeState()["captureSource"]?.toString().orEmpty()
            ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE or
                (if (microphoneEnabled && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R)
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE else 0) or
                (if (source == "internalMedia") ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK else 0) or
                (if (projectionEnabled) ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION else 0)
        } else 0
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) startForeground(id, notification(), flags)
        else startForeground(id, notification())
    }

    private fun onRuntimeStateChanged() {
        if (activeState()["running"] == true) {
            startupGraceDeadlineMs = 0L
            lifecycleHandler.removeCallbacks(startupExpiry)
            cleanupStarted = false
            updateNotification()
            return
        }
        val remaining = startupGraceDeadlineMs - SystemClock.elapsedRealtime()
        if (remaining > 0L) {
            lifecycleHandler.removeCallbacks(startupExpiry)
            lifecycleHandler.postDelayed(startupExpiry, remaining)
        } else finishWithoutActiveSession()
    }

    @Synchronized private fun finishWithoutActiveSession() {
        RoomCallHold.clear()
        if (cleanupStarted) return
        cleanupStarted = true
        startupGraceDeadlineMs = 0L
        lifecycleHandler.removeCallbacks(startupExpiry)
        overlay?.hide()
        getSharedPreferences("wave_active_session", Context.MODE_PRIVATE).edit().clear().apply()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    fun refreshRoomNotification() = updateNotification()

    private fun updateNotification() {
        if (activeState()["running"] != true) {
            onRuntimeStateChanged()
            return
        }
        try {
            val id = notificationId()
            if (lastNotificationId != id) {
                (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(lastNotificationId)
                lastNotificationId = id
                promoteForeground()
            } else {
                (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).notify(id, notification())
            }
        } catch (_: Exception) {}
    }

    private fun ensureExternalMediaSession(state: Map<String, Any?>, roomName: String, role: String): android.media.session.MediaSession {
        var mediaSession = externalMediaSession
        if (mediaSession == null) {
            mediaSession = android.media.session.MediaSession(this, "WAVE Audio Share").apply {
                setFlags(android.media.session.MediaSession.FLAG_HANDLES_MEDIA_BUTTONS or
                    android.media.session.MediaSession.FLAG_HANDLES_TRANSPORT_CONTROLS)
                setCallback(object : android.media.session.MediaSession.Callback() {
                    override fun onPlay() {
                        toggleSharedAudio()
                        updateNotification()
                    }
                    override fun onPause() {
                        toggleSharedAudio()
                        updateNotification()
                    }
                    override fun onStop() {
                        startService(Intent(this@MeshForegroundService, MeshForegroundService::class.java).setAction(ACTION_STOP))
                    }
                })
            }
            externalMediaSession = mediaSession
        }
        val playing = state["playbackEnabled"] != false
        mediaSession.setMetadata(android.media.MediaMetadata.Builder()
            .putString(android.media.MediaMetadata.METADATA_KEY_TITLE, "WAVE · Audio Share")
            .putString(android.media.MediaMetadata.METADATA_KEY_ARTIST, "$roomName · $role")
            .putString(android.media.MediaMetadata.METADATA_KEY_ALBUM, "Live audio session")
            .build())
        val actions = android.media.session.PlaybackState.ACTION_PLAY or
            android.media.session.PlaybackState.ACTION_PAUSE or
            android.media.session.PlaybackState.ACTION_PLAY_PAUSE or
            android.media.session.PlaybackState.ACTION_STOP
        mediaSession.setPlaybackState(android.media.session.PlaybackState.Builder()
            .setActions(actions)
            .setState(if (playing) android.media.session.PlaybackState.STATE_PLAYING
                else android.media.session.PlaybackState.STATE_PAUSED,
                android.media.session.PlaybackState.PLAYBACK_POSITION_UNKNOWN, 1f)
            .build())
        mediaSession.isActive = true
        return mediaSession
    }

    private fun releaseExternalMediaSession() {
        externalMediaSession?.isActive = false
        externalMediaSession?.release()
        externalMediaSession = null
    }

    private fun notification(): Notification {
        val state = activeState()
        val prefs = getSharedPreferences("wave_active_session", Context.MODE_PRIVATE)
        val translation = activeFeature() == "translation"
        val mode = prefs.getString("mode", activeMode()) ?: activeMode()
        val host = state["host"] == true
        val connected = (state["connected"] as? Number)?.toInt() ?: 0
        val roomName = (state["sessionName"] ?: prefs.getString("sessionName", "WAVE Room")).toString()
        val role = if (host) "Host" else "Receiver"
        val method = when (mode) { "bluetooth" -> "Bluetooth"; "hotspot" -> "Hotspot"; else -> "Wi-Fi" }
        val sourceLanguage = prefs.getString("sourceLanguage", "").orEmpty()
        val targetLanguage = prefs.getString("targetLanguage", "").orEmpty()
        val languagePair = if (translation && sourceLanguage.isNotBlank() && targetLanguage.isNotBlank())
            "$sourceLanguage → $targetLanguage · " else ""
        val openIntent = Intent(this, MainActivity::class.java)
            .putExtra(if (translation) "wave_open_translation_room" else "wave_open_session_controls", true)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val open = PendingIntent.getActivity(this, if (translation) 30 else 31, openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val stop = PendingIntent.getService(this, 32,
            Intent(this, MeshForegroundService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val builder = Notification.Builder(this, if (translation) CHANNEL_TRANSLATION else CHANNEL_AUDIO)
            .setSmallIcon(if (translation) R.drawable.wave_notification_translate else R.drawable.wave_notification_audio)
            .setColor(0xFF00686C.toInt())
            .setContentTitle(if (translation) "WAVE Live Translation" else "WAVE Audio Share")
            .setContentText(if (translation) "$languagePair$role · $method · $connected connected"
                else "$roomName · $role · $method · $connected connected")
            .setContentIntent(open)
            .setCategory(Notification.CATEGORY_SERVICE)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
        if (RoomCallHold.held) {
            releaseExternalMediaSession()
            builder.setContentText("Paused for WAVE Call")
                .addAction(Notification.Action.Builder(android.R.drawable.ic_menu_view, "Open", open).build())
            return builder.build()
        }
        if (!translation && state["captureSource"]?.toString() == "deviceAudio") {
            val session = ensureExternalMediaSession(state, roomName, role)
            builder.setStyle(Notification.MediaStyle()
                .setMediaSession(session.sessionToken)
                .setShowActionsInCompactView(0, 1, 2))
        } else if (translation || state["captureSource"]?.toString() != "deviceAudio") {
            releaseExternalMediaSession()
        } else {
            releaseExternalMediaSession()
        }
        if (translation) {
            builder.setSubText("$roomName · Live translation session")
                .addAction(Notification.Action.Builder(android.R.drawable.ic_menu_view, "Open", open).build())
                .addAction(Notification.Action.Builder(android.R.drawable.ic_menu_close_clear_cancel, "Leave", stop).build())
        } else {
            if (host) {
                val mic = PendingIntent.getService(this, 33,
                    Intent(this, MeshForegroundService::class.java).setAction(ACTION_TOGGLE_MIC),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
                builder.addAction(Notification.Action.Builder(
                    android.R.drawable.ic_lock_silent_mode, if (microphoneEnabled) "Unmute" else "Mute", mic).build())
            }
            val playback = PendingIntent.getService(this, 34,
                Intent(this, MeshForegroundService::class.java).setAction(ACTION_TOGGLE_AUDIO),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            builder.addAction(Notification.Action.Builder(
                if (state["playbackEnabled"] == false) android.R.drawable.ic_media_play else android.R.drawable.ic_media_pause,
                if (state["playbackEnabled"] == false) "Resume" else "Pause", playback).build())
            if (!host) {
                builder.addAction(Notification.Action.Builder(android.R.drawable.ic_menu_manage, "Volume", open).build())
            }
            builder.addAction(Notification.Action.Builder(android.R.drawable.ic_menu_view, "Devices", open).build())
            builder.addAction(Notification.Action.Builder(android.R.drawable.ic_menu_close_clear_cancel,
                if (host) "Stop Sharing" else "Leave Session", stop).build())
        }
        return builder.build()
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        stopService(Intent(this, WaveTranslationOverlayService::class.java))
        onStartCommand(Intent(this, MeshForegroundService::class.java).setAction(ACTION_STOP), 0, 0)
        super.onTaskRemoved(rootIntent)
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        overlay?.onConfigurationChanged()
    }

    override fun onDestroy() {
        lifecycleHandler.removeCallbacksAndMessages(null)
        overlay?.release()
        overlay = null
        releaseExternalMediaSession()
        MeshRuntime.unobserve(stateObserver)
        LanRuntime.unobserve(stateObserver)
        MeshRuntime.get(this).stop()
        LanRuntime.get(this).stop()
        getSharedPreferences("wave_active_session", Context.MODE_PRIVATE).edit().clear().apply()
        stopForeground(STOP_FOREGROUND_REMOVE)
        projectionEnabled = false
        microphoneEnabled = false
        instance = null
        super.onDestroy()
    }
}
