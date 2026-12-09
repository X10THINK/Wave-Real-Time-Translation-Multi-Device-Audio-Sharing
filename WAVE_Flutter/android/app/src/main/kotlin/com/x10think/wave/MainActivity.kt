package com.x10think.wave

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.provider.Settings
import android.provider.MediaStore
import android.content.ContentUris
import android.net.Uri
import android.media.MediaMetadataRetriever
import android.media.Ringtone
import android.media.RingtoneManager
import android.os.Handler
import android.os.Looper
import java.io.File
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.platform.PlatformViewRegistry

/** Android transport/lifecycle bridge: all raw audio stays native, never passes through Dart. */
class MainActivity:FlutterActivity() {
    private var pendingTranslationAction: String? = null
    private var translationActionChannel: MethodChannel? = null
    private val nearby by lazy { WaveBluetoothDiscovery(this) }
    private val commands="wave.native/commands"
    private val events="wave.native/events"
    private val mesh by lazy {MeshRuntime.get(applicationContext)}
    private val lan by lazy {LanRuntime.get(applicationContext)}
    private val mediaIo=java.util.concurrent.Executors.newSingleThreadExecutor()
    private var mode=""
    private val sessionPrefs by lazy { getSharedPreferences("wave_active_session", Context.MODE_PRIVATE) }
    /** FlutterActivity can be recreated while the native foreground session stays alive. */
    private fun activeMode(): String = when {
        mesh.isRunning() -> "bluetooth"
        lan.isRunning() -> if (mode == "hotspot" || (mode.isBlank() && sessionPrefs.getString("mode", "") == "hotspot")) "hotspot" else "wifi"
        else -> ""
    }
    private var sink:EventChannel.EventSink?=null
    private var callAudioEventSink:EventChannel.EventSink?=null
    private var callTranslatedAudioPlayer:CallTranslatedAudioPlayer?=null
    private var shareMethodChannel:MethodChannel?=null
    private var pendingSharedMedia:Map<String,String>?=null
    private var callActionChannel:MethodChannel?=null
    private var pendingCallAction:Map<String,String>?=null
    private var activeCallActionChannel:MethodChannel?=null
    private var pendingActiveCallAction:Map<String,String>?=null
    private var appActionChannel:MethodChannel?=null
    private var pendingAppAction:String?=null
    private var meshObserver:((Map<String,Any?>)->Unit)?=null
    private var lanObserver:((Map<String,Any?>)->Unit)?=null
    private var permissionResult:MethodChannel.Result?=null
    private var projectionResult:MethodChannel.Result?=null
    private val permissionReq=4102
    private val projectionReq=4103
    private val ringtoneHandler = Handler(Looper.getMainLooper())
    private var incomingRingtone: Ringtone? = null
    private val repeatRingtone = object : Runnable {
        override fun run() {
            val ringtone = incomingRingtone ?: return
            if (!ringtone.isPlaying) ringtone.play()
            ringtoneHandler.postDelayed(this, 1000)
        }
    }

    private fun setIncomingRingtone(active: Boolean) {
        if (!active) {
            ringtoneHandler.removeCallbacks(repeatRingtone)
            incomingRingtone?.stop()
            incomingRingtone = null
            return
        }
        if (incomingRingtone != null) return
        val uri = RingtoneManager.getActualDefaultRingtoneUri(this, RingtoneManager.TYPE_RINGTONE)
            ?: return // Respect the system's silent ringtone selection.
        val ringtone = RingtoneManager.getRingtone(this, uri) ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) ringtone.isLooping = true
        ringtone.play()
        incomingRingtone = ringtone
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            ringtoneHandler.postDelayed(repeatRingtone, 1000)
        }
    }

    override fun onPause() {
        setIncomingRingtone(false)
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        if (MeshForegroundService.instance != null && isActive()) {
            startService(Intent(this, MeshForegroundService::class.java).setAction(MeshForegroundService.ACTION_HIDE_OVERLAY))
        }
        val callPrefs = getSharedPreferences("wave_active_call", Context.MODE_PRIVATE)
        if (callPrefs.getBoolean("active", false) && WaveCallForegroundService.instance != null) {
            startService(Intent(this, WaveCallForegroundService::class.java).setAction(WaveCallForegroundService.ACTION_HIDE_OVERLAY))
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (!Settings.canDrawOverlays(this)) return
        val callPrefs = getSharedPreferences("wave_active_call", Context.MODE_PRIVATE)
        val callActive = callPrefs.getBoolean("active", false) && WaveCallForegroundService.instance != null
        if (callActive) {
            startService(Intent(this, WaveCallForegroundService::class.java).setAction(WaveCallForegroundService.ACTION_SHOW_OVERLAY))
        } else if (isActive() && sessionPrefs.getString("feature", "audio") == "audio" &&
            MeshForegroundService.instance != null) {
            startService(Intent(this, MeshForegroundService::class.java).setAction(MeshForegroundService.ACTION_SHOW_OVERLAY))
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val overlayAction = intent.getStringExtra("wave_translation_overlay_action")
        if (!overlayAction.isNullOrBlank()) {
            pendingTranslationAction = overlayAction
            translationActionChannel?.invokeMethod("overlayAction", overlayAction)
        }

        val callId = intent.getStringExtra("wave_call_id")
        val callAction = intent.getStringExtra("wave_call_action")
        if (!callId.isNullOrBlank() && !callAction.isNullOrBlank()) {
            val payload = mapOf("callId" to callId, "action" to callAction)
            if (callAction in setOf("toggleMute", "toggleSpeaker", "end")) {
                pendingActiveCallAction = payload
                activeCallActionChannel?.invokeMethod("activeCallAction", payload)
            } else {
                pendingCallAction = payload
                callActionChannel?.invokeMethod("incomingCallAction", payload)
            }
        }
        val appAction = when {
            intent.getBooleanExtra("wave_open_music_player", false) -> "music"
            intent.getBooleanExtra("wave_open_translation_room", false) -> "translation"
            intent.getBooleanExtra("wave_open_session_controls", false) -> "session"
            else -> null
        }
        if (appAction != null) {
            pendingAppAction = appAction
            appActionChannel?.invokeMethod("openAction", appAction)
        }
        val shared = sharedMediaFromIntent(intent)
        if (shared != null) {
            pendingSharedMedia = shared
            shareMethodChannel?.invokeMethod("onSharedMedia", shared)
        }
    }

    private fun sharedMediaFromIntent(source: Intent?): Map<String, String>? {
        val incoming = source ?: return null
        if (incoming.action != Intent.ACTION_SEND) return null
        val mime = incoming.type?.lowercase().orEmpty()
        val kind = when {
            mime.startsWith("audio/") -> "audio"
            mime.startsWith("video/") -> "video"
            else -> return null
        }
        val uri = if (Build.VERSION.SDK_INT >= 33) {
            incoming.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            (incoming.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri)
        } ?: incoming.clipData?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.uri
            ?: return null
        val name = try {
            contentResolver.query(uri, arrayOf(android.provider.OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val index = cursor.getColumnIndex(android.provider.OpenableColumns.DISPLAY_NAME)
                    if (index >= 0) cursor.getString(index) else null
                } else null
            }
        } catch (_: Exception) { null } ?: uri.lastPathSegment ?: "Shared media"
        return mapOf("uri" to uri.toString(), "name" to name, "mimeType" to mime, "kind" to kind)
    }

    override fun configureFlutterEngine(flutterEngine:FlutterEngine){
        super.configureFlutterEngine(flutterEngine)
        pendingSharedMedia = sharedMediaFromIntent(intent)
        shareMethodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "wave.share/intent")
        shareMethodChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getPendingSharedMedia" -> {
                    result.success(pendingSharedMedia)
                    pendingSharedMedia = null
                }
                else -> result.notImplemented()
            }
        }
        translationActionChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "wave.translation/overlay_actions")
        translationActionChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getPendingAction" -> result.success(pendingTranslationAction)
                "clearPendingAction" -> { pendingTranslationAction = null; result.success(true) }
                else -> result.notImplemented()
            }
        }
        val initialOverlayAction = pendingTranslationAction ?: intent?.getStringExtra("wave_translation_overlay_action")
        if (!initialOverlayAction.isNullOrBlank()) pendingTranslationAction = initialOverlayAction
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "wave.translation/overlay_control")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "hasPermission" -> result.success(Settings.canDrawOverlays(this))
                        "requestPermission" -> {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this)) {
                                startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName")))
                            }
                            result.success(true)
                        }
                        "show" -> {
                            if (!Settings.canDrawOverlays(this)) result.success(false)
                            else {
                                startService(Intent(this, WaveTranslationOverlayService::class.java)
                                    .setAction(WaveTranslationOverlayService.ACTION_SHOW)
                                    .putExtra("micEnabled", call.argument<Boolean>("micEnabled") ?: false)
                                    .putExtra("title", call.argument<String>("title") ?: "WAVE Translate"))
                                result.success(true)
                            }
                        }
                        "update" -> {
                            if (Settings.canDrawOverlays(this)) startService(Intent(this, WaveTranslationOverlayService::class.java)
                                .setAction(WaveTranslationOverlayService.ACTION_UPDATE)
                                .putExtra("micEnabled", call.argument<Boolean>("micEnabled") ?: false)
                                .putExtra("title", call.argument<String>("title") ?: "WAVE Translate"))
                            result.success(true)
                        }
                        "hide" -> {
                            stopService(Intent(this, WaveTranslationOverlayService::class.java))
                            result.success(true)
                        }
                        else -> result.notImplemented()
                    }
                } catch (error: Exception) {
                    result.error("OVERLAY", error.message ?: "Floating controls unavailable", null)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "wave.translation/foreground")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "setMicActive" -> {
                            val enabled = call.argument<Boolean>("enabled") ?: false
                            val service = MeshForegroundService.instance ?: error("Active WAVE session service required")
                            if (enabled) service.enableTranslationMicrophone() else service.disableMicrophone()
                            result.success(true)
                        }
                        else -> result.notImplemented()
                    }
                } catch (error: Exception) {
                    result.error("TRANSLATION_FOREGROUND", error.message ?: "Microphone service unavailable", null)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "wave.call/ringtone")
            .setMethodCallHandler { call, result ->
                if (call.method != "setActive") {
                    result.notImplemented()
                } else {
                    runCatching { setIncomingRingtone(call.arguments == true) }
                    result.success(null)
                }
            }
        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "wave.call/translated_audio/events",
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                callAudioEventSink = events
                callTranslatedAudioPlayer?.let {
                    events.success(it.metrics() + mapOf("type" to "snapshot"))
                }
            }
            override fun onCancel(arguments: Any?) { callAudioEventSink = null }
        })
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "wave.call/translated_audio",
        ).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "start" -> {
                        val current = callTranslatedAudioPlayer
                        if (current != null) {
                            result.success(current.metrics())
                        } else {
                            val player = CallTranslatedAudioPlayer(this) { event ->
                                runOnUiThread { callAudioEventSink?.success(event) }
                            }
                            try {
                                val metrics = player.start(
                                    prebufferMs = call.argument<Int>("prebufferMs") ?: 120,
                                    maxPendingMs = call.argument<Int>("maxPendingMs") ?: 320,
                                )
                                callTranslatedAudioPlayer = player
                                result.success(metrics)
                            } catch (error: Throwable) {
                                player.stop()
                                throw error
                            }
                        }
                    }
                    "write" -> {
                        val player = checkNotNull(callTranslatedAudioPlayer) {
                            "Translated call AudioTrack has not been started"
                        }
                        val pcm = checkNotNull(call.argument<ByteArray>("pcm")) {
                            "Translated call PCM is missing"
                        }
                        if (player.enqueue(pcm)) result.success(player.metrics())
                        else result.error("QUEUE_FULL", "Translated call PCM queue is full", player.metrics())
                    }
                    "metrics" -> result.success(
                        callTranslatedAudioPlayer?.metrics() ?: mapOf("running" to false),
                    )
                    "stop" -> {
                        val player = callTranslatedAudioPlayer
                        callTranslatedAudioPlayer = null
                        result.success(player?.stop() ?: mapOf("running" to false))
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Throwable) {
                result.error("CALL_AUDIO", error.message ?: error.javaClass.simpleName, null)
            }
        }
        callActionChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "wave.call/incoming_action")
        callActionChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getPendingAction" -> result.success(pendingCallAction)
                "clearPendingAction" -> { pendingCallAction = null; result.success(true) }
                else -> result.notImplemented()
            }
        }
        val initialCallAction = pendingCallAction ?: intent?.let { source ->
            val callId = source.getStringExtra("wave_call_id")
            val action = source.getStringExtra("wave_call_action")
            if (!callId.isNullOrBlank() && !action.isNullOrBlank() &&
                action !in setOf("toggleMute", "toggleSpeaker", "end"))
                mapOf("callId" to callId, "action" to action) else null
        }
        if (initialCallAction != null) pendingCallAction = initialCallAction
        activeCallActionChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "wave.call/active_actions")
        activeCallActionChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getPendingAction" -> result.success(pendingActiveCallAction)
                "clearPendingAction" -> { pendingActiveCallAction = null; result.success(true) }
                else -> result.notImplemented()
            }
        }
        val initialActiveCallAction = pendingActiveCallAction ?: intent?.let { source ->
            val id = source.getStringExtra("wave_call_id")
            val action = source.getStringExtra("wave_call_action")
            if (!id.isNullOrBlank() && !action.isNullOrBlank() &&
                action in setOf("toggleMute", "toggleSpeaker", "end"))
                mapOf("callId" to id, "action" to action) else null
        }
        if (initialActiveCallAction != null) pendingActiveCallAction = initialActiveCallAction
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "wave.call/notification")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "hasPermission" -> result.success(WaveCallNotifications.hasPermission(this))
                        "requestPermission" -> {
                            if (Build.VERSION.SDK_INT >= 33 && !WaveCallNotifications.hasPermission(this)) {
                                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4105)
                            }
                            result.success(true)
                        }
                        "showIncoming" -> {
                            val callId = call.argument<String>("callId") ?: error("Missing call ID")
                            val caller = call.argument<String>("caller") ?: "WAVE User"
                            result.success(WaveCallNotifications.showIncoming(this, callId, caller))
                        }
                        "startOngoing" -> {
                            val callId = call.argument<String>("callId") ?: error("Missing call ID")
                            val caller = call.argument<String>("caller") ?: "WAVE User"
                            val startedAt = call.argument<Number>("startedAt")?.toLong() ?: System.currentTimeMillis()
                            if (!WaveCallNotifications.hasPermission(this) ||
                                checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
                                result.success(false)
                            } else {
                                val serviceIntent = Intent(this, WaveCallForegroundService::class.java)
                                    .setAction(WaveCallForegroundService.ACTION_START)
                                    .putExtra("callId", callId)
                                    .putExtra("caller", caller)
                                    .putExtra("startedAt", startedAt)
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(serviceIntent)
                                else startService(serviceIntent)
                                result.success(true)
                            }
                        }
                        "updateOngoing" -> {
                            val callId = call.argument<String>("callId") ?: ""
                            if (callId.isNotBlank()) startService(Intent(this, WaveCallForegroundService::class.java)
                                .setAction(WaveCallForegroundService.ACTION_UPDATE_CALL)
                                .putExtra("muted", call.argument<Boolean>("muted") ?: false)
                                .putExtra("speaker", call.argument<Boolean>("speaker") ?: true)
                                .putExtra("caller", call.argument<String>("caller") ?: "WAVE User")
                                .putExtra("startedAt", call.argument<Number>("startedAt")?.toLong() ?: System.currentTimeMillis()))
                            result.success(true)
                        }
                        "stopOngoing" -> {
                            startService(Intent(this, WaveCallForegroundService::class.java)
                                .setAction(WaveCallForegroundService.ACTION_STOP))
                            result.success(true)
                        }
                        "cancel" -> {
                            val callId = call.argument<String>("callId") ?: ""
                            if (callId.isNotEmpty()) WaveCallNotifications.cancel(this, callId)
                            result.success(true)
                        }
                        else -> result.notImplemented()
                    }
                } catch (error: Exception) {
                    result.error("CALL_NOTIFICATION", error.message ?: "Call notification unavailable", null)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "wave.floating/controls")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "hasPermission" -> result.success(Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(this))
                        "requestPermission" -> {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this)) {
                                startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName")))
                            }
                            result.success(true)
                        }
                        "hide" -> {
                            if (MeshForegroundService.instance != null) startService(Intent(this, MeshForegroundService::class.java).setAction(MeshForegroundService.ACTION_HIDE_OVERLAY))
                            if (getSharedPreferences("wave_active_call", Context.MODE_PRIVATE).getBoolean("active", false) && WaveCallForegroundService.instance != null)
                                startService(Intent(this, WaveCallForegroundService::class.java).setAction(WaveCallForegroundService.ACTION_HIDE_OVERLAY))
                            result.success(true)
                        }
                        "show" -> {
                            val callActive = getSharedPreferences("wave_active_call", Context.MODE_PRIVATE)
                                .getBoolean("active", false) && WaveCallForegroundService.instance != null
                            if (!Settings.canDrawOverlays(this)) result.success(false)
                            else if (callActive) {
                                startService(Intent(this, WaveCallForegroundService::class.java).setAction(WaveCallForegroundService.ACTION_SHOW_OVERLAY))
                                result.success(true)
                            } else if (isActive() && sessionPrefs.getString("feature", "audio") == "audio") {
                                startService(Intent(this, MeshForegroundService::class.java).setAction(MeshForegroundService.ACTION_SHOW_OVERLAY))
                                result.success(true)
                            } else result.success(false)
                        }
                        "openBatterySettings" -> {
                            startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                            result.success(true)
                        }
                        "hasNotificationPermission" -> result.success(Build.VERSION.SDK_INT < 33 ||
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED)
                        "requestNotificationPermission" -> {
                            if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4106)
                            }
                            result.success(true)
                        }
                        else -> result.notImplemented()
                    }
                } catch (error: Exception) {
                    result.error("WAVE_FLOATING", error.message ?: "WAVE system controls unavailable", null)
                }
            }
        appActionChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "wave.app/notification_actions")
        appActionChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getPendingAction" -> result.success(pendingAppAction)
                "clearPendingAction" -> { pendingAppAction = null; result.success(true) }
                else -> result.notImplemented()
            }
        }
        val initialAppAction = pendingAppAction ?: intent?.let { source ->
            when {
                source.getBooleanExtra("wave_open_music_player", false) -> "music"
                source.getBooleanExtra("wave_open_translation_room", false) -> "translation"
                source.getBooleanExtra("wave_open_session_controls", false) -> "session"
                else -> null
            }
        }
        if (!initialAppAction.isNullOrBlank()) pendingAppAction = initialAppAction
        mode = activeMode() // Recover persisted Activity state after notification tap/rotation.
        flutterEngine.platformViewsController.registry.registerViewFactory("wave/native_video",WaveVideoViewFactory())
        meshObserver={data->runOnUiThread {sink?.success(state())}}
        lanObserver={data->runOnUiThread {sink?.success(state())}}
        meshObserver?.let{MeshRuntime.observe(it)}
        lanObserver?.let{LanRuntime.observe(it)}
        EventChannel(flutterEngine.dartExecutor.binaryMessenger,events).setStreamHandler(object:EventChannel.StreamHandler{
            override fun onListen(arguments:Any?,events:EventChannel.EventSink){sink=events;push()}
            override fun onCancel(arguments:Any?){sink=null}
        })
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger,commands).setMethodCallHandler{call,result->
            try {
                when(call.method){
                    "permissions"->{
                        val bt=call.argument<Boolean>("bluetooth")?:false
                        val needsMic=call.argument<Boolean>("host")?:true
                        val missing=requiredPermissions(bt,needsMic).filter{checkSelfPermission(it)!=PackageManager.PERMISSION_GRANTED}
                        if(missing.isEmpty())result.success(true)
                        else if(permissionResult!=null)result.error("BUSY","Another permission request is open",null)
                        else{permissionResult=result;requestPermissions(missing.toTypedArray(),permissionReq)}
                    }
                    "start"->{
                        if (isActive()) {
                            result.error("SESSION_ACTIVE", "An existing WAVE session is still running. Resume it or confirm Stop & Start New.", state())
                        } else {
                        val next=call.argument<String>("mode")?:"wifi"
                        require(next == "wifi" || next == "hotspot" || next == "bluetooth") { "Unsupported network mode" }
                        if(next!="bluetooth")check(usableLanAddress()!=null) {
                            if(next=="hotspot")
                                "Host: enable your hotspot; Receiver: connect to Host hotspot, then retry"
                            else "Connect this phone to reachable Wi-Fi, then retry"
                        }
                        val room=call.argument<String>("room")?:""
                        val host=call.argument<Boolean>("host")?:false
                        val invite=call.argument<String>("invite") ?: ""
                        // Reject legacy/insecure room-code-only sessions.
                        SecureEnvelope(invite, room)
                        check(requiredPermissions(next=="bluetooth",false).all{checkSelfPermission(it)==PackageManager.PERMISSION_GRANTED}){
                            "Grant required Android audio and wireless permissions first"
                        }
                        mode = next
                        sessionPrefs.edit()
                            .putLong("startedAt", System.currentTimeMillis())
                            .putString("mode", next)
                            .putString("feature", call.argument<String>("feature") ?: "audio")
                            .putString("sessionName", call.argument<String>("name") ?: "WAVE Room")
                            .putString("sourceLanguage", call.argument<String>("sourceLanguage") ?: "")
                            .putString("targetLanguage", call.argument<String>("targetLanguage") ?: "")
                            .apply()
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(Intent(this,MeshForegroundService::class.java).putExtra("host", host))
                        } else startService(Intent(this,MeshForegroundService::class.java).putExtra("host", host))
                        try {
                            if(next=="bluetooth") mesh.start(room,host,invite,call.argument<Boolean>("approval")?:false,call.argument<Int>("capacity")?:10,call.argument<String>("displayName")?:"Listener")
                            else lan.start(room,call.argument<String>("name")?:"WAVE Room",host,
                                call.argument<Boolean>("approval")?:false,call.argument<Int>("capacity")?:10,invite,call.argument<String>("displayName")?:"Listener",isHotspot=next=="hotspot")
                            val initialVolume=call.argument<Double>("volume")?:0.8
                            if(next=="bluetooth")mesh.setPlayback(true,initialVolume) else lan.setPlayback(true,initialVolume)
                            result.success(state())
                        } catch(e:Exception){
                            sessionPrefs.edit().clear().apply()
                            stopService(Intent(this,MeshForegroundService::class.java))
                            throw e
                        }
                        }
                    }
                    "invite"->result.success(if (isHost()) { if(activeMode()=="bluetooth") mesh.inviteSecretForHost() else lan.inviteSecretForHost() } else "")
                    "join"->{
                        check(activeMode()!="bluetooth") {"Select a paired Bluetooth peer to connect"}
                        lan.join(call.argument<String>("ip"))
                        result.success(state())
                    }
                    "state"->result.success(state())
                    "stop"->{
                        RoomCallHold.clear()
                        nearby.leaveRoom()
                        mesh.stop();lan.stop()
                        startService(Intent(this,WaveMediaService::class.java).setAction(WaveMediaService.STOP))
                        stopService(Intent(this,MeshForegroundService::class.java))
                        mode="";sessionPrefs.edit().clear().apply();result.success(state())
                    }
                    "translationCaption" -> {
                        check(isActive() && isHost() &&
                            sessionPrefs.getString("feature", "") == "translation") {
                            "Translation requires an active Live Translation Host room"
                        }
                        val language=call.argument<String>("language") ?: ""
                        val caption=call.argument<String>("text") ?: ""
                        check(language=="ta" || language=="en") { "Unsupported translation language" }
                        if(activeMode()=="bluetooth") mesh.broadcastTranslationCaption(language,caption)
                        else lan.broadcastTranslationCaption(language,caption)
                        result.success(true)
                    }
                    "translationRelayNetwork" -> {
                        val current = state()
                        val mode = current["mode"]
                        if (!isActive() || current["feature"] != "translation" ||
                            (mode != "wifi" && mode != "hotspot")) {
                            result.success(null)
                        } else {
                            val ip = current["localIp"]?.toString()
                            val address = java.net.NetworkInterface.getNetworkInterfaces()?.toList()
                                ?.flatMap { it.interfaceAddresses }
                                ?.firstOrNull { it.address.hostAddress == ip && it.broadcast != null }
                            result.success(address?.let {
                                mapOf("address" to ip, "broadcast" to it.broadcast.hostAddress,
                                    "prefix" to it.networkPrefixLength.toInt())
                            })
                        }
                    }
                    "holdRoomForCall" -> {
                        val current = state()
                        val room = requireNotNull(call.argument<String>("room"))
                        check(isActive() && current["room"] == room) { "The active room changed" }
                        check(MeshForegroundService.instance != null) { "Room service unavailable" }
                        val bluetooth = activeMode() == "bluetooth"
                        val host = current["host"] == true
                        val media = WaveMediaService.instance?.player
                        val internal = current["captureSource"] == "internalMedia"
                        val volume = (current["volume"] as? Number)?.toDouble() ?: 0.7
                        RoomCallHold.begin(RoomCallHold.Room(
                            room, host, !host && current["playbackEnabled"] != false,
                            internal && media?.playWhenReady == true,
                        ))
                        try {
                            media?.pause()
                            if (host) {
                                if (!internal) {
                                    if (bluetooth) mesh.setMic(false) else lan.setMic(false)
                                }
                                if (bluetooth) mesh.setGlobalPlaybackState(false) else lan.setGlobalPlaybackState(false)
                            } else {
                                if (bluetooth) mesh.setPlayback(false, volume) else lan.setPlayback(false, volume)
                            }
                            MeshForegroundService.instance?.disableMicrophone()
                            MeshForegroundService.instance?.refreshRoomNotification()
                            result.success(state())
                            push()
                        } catch (e: Exception) {
                            // Expose recovery even if a late pause step failed.
                            RoomCallHold.callEnded()
                            push()
                            throw e
                        }
                    }
                    "roomCallEnded" -> {
                        RoomCallHold.callEnded()
                        MeshForegroundService.instance?.refreshRoomNotification()
                        result.success(state())
                        push()
                    }
                    "resumeHeldRoom" -> {
                        val saved = requireNotNull(RoomCallHold.room)
                        val current = state()
                        check(!RoomCallHold.inCall && isActive() &&
                            current["room"] == saved.id && current["host"] == saved.host) {
                            "The original room is no longer available"
                        }
                        val media = WaveMediaService.instance?.player
                        if (saved.resumeMedia) check(media != null && media.mediaItemCount > 0) {
                            "The original media is unavailable"
                        }
                        val bluetooth = activeMode() == "bluetooth"
                        val volume = (current["volume"] as? Number)?.toDouble() ?: 0.7
                        if (saved.resumeReceiver) {
                            if (bluetooth) mesh.setPlayback(true, volume) else lan.setPlayback(true, volume)
                        }
                        RoomCallHold.clear()
                        if (saved.resumeMedia) {
                            media?.play()
                            if (bluetooth) mesh.setGlobalPlaybackState(true) else lan.setGlobalPlaybackState(true)
                        }
                        MeshForegroundService.instance?.refreshRoomNotification()
                        result.success(state())
                        push()
                    }
                    "roomPlayback" -> {
                        check(!RoomCallHold.held) { "Room paused for WAVE Call" }
                        check(isActive() && isHost()) { "Host-only playback action" }
                        val play=call.argument<Boolean>("play") ?: false
                        if(activeMode()=="bluetooth")mesh.setGlobalPlaybackState(play)
                        else lan.setGlobalPlaybackState(play)
                        result.success(state())
                    }
                    "receiverControl"->{
                        val id=call.argument<String>("id")?:""
                        val action=call.argument<String>("action")?:""
                        val gain=call.argument<Int>("value")?:100
                        check(isActive() && isHost()) { "Host-only action" }
                        if(activeMode()=="bluetooth")mesh.controlReceiver(id,action,gain)
                        else lan.controlReceiver(id,action,gain)
                        result.success(true)
                    }
                    "receiverPlayback"->{
                        check(!RoomCallHold.held) { "Room paused for WAVE Call" }
                        check(isActive() && !isHost()) { "Receiver-only control" }
                        val play=call.argument<Boolean>("play")?:true
                        val vol=(state()["volume"] as? Number)?.toDouble()?:0.7
                        if(activeMode()=="bluetooth")mesh.setPlayback(play,vol)
                        else lan.setPlayback(play,vol)
                        result.success(state())
                    }
                    "scanDevices" -> nearby.scan(result)
                    "cancelScan" -> { nearby.cancelScan(); result.success(true) }
                    "discoverable" -> {
                        startActivity(Intent(android.bluetooth.BluetoothAdapter.ACTION_REQUEST_DISCOVERABLE)
                            .putExtra(android.bluetooth.BluetoothAdapter.EXTRA_DISCOVERABLE_DURATION, 120))
                        result.success(true)
                    }
                    "pairedDevices"->result.success(mesh.pairedDevices())
                    "bluetoothReady"->result.success(mesh.bluetoothReady())
                    "wifiReady"->{
                        val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE)
                            as android.net.wifi.WifiManager
                        result.success(wifi.isWifiEnabled)
                    }
                    "connectBluetooth"->{check(activeMode()=="bluetooth");val room = mesh.state()["room"]; nearby.connect(call.argument<String>("address") ?: "", result) { address ->
                        check(mesh.isRunning() && !isHost() && mesh.state()["room"] == room) { "Bluetooth room changed" }
                        mesh.connectTo(address)
                    }}
                    "disconnectBluetooth"->{mesh.disconnect(call.argument<String>("address")?:"");result.success(true)}
                    "approve"->{if(activeMode()=="bluetooth")mesh.approve(call.argument<String>("id")?:"",call.argument<Boolean>("allow")?:false) else lan.approve(call.argument<String>("id")?:"",call.argument<Boolean>("allow")?:false);result.success(true)}
                    "remove" -> {
                        check(isHost() && call.argument<String>("room") == state()["room"]) { "Room changed" }
                        val id = requireNotNull(call.argument<String>("id"))
                        if(activeMode()=="bluetooth") mesh.blockPeer(id) else lan.disconnect(id)
                        result.success(true);push()
                    }
                    "mic"->{val enabled=call.argument<Boolean>("enabled")?:false
                        if(enabled && isHost()) {
                            check(!RoomCallHold.held) { "Room paused for WAVE Call" }
                            MeshForegroundService.instance?.enableHostMicrophone()
                                ?:error("Active foreground service required")
                        } else if (!enabled) {
                            MeshForegroundService.instance?.disableMicrophone()
                        }
                        if(activeMode()=="bluetooth")mesh.setMic(enabled) else lan.setMic(enabled)
                        result.success(true)
                    }
                    "volume"->{val enabled=!RoomCallHold.held && (call.argument<Boolean>("enabled")?:true)
                        val volume=(call.argument<Double>("volume")?:0.7).coerceIn(0.0,1.0)
                        if(activeMode()=="bluetooth")mesh.setPlayback(enabled,volume) else lan.setPlayback(enabled,volume)
                        result.success(true)
                    }
                    "targetDelay"->{val ms=call.argument<Int>("milliseconds")?:280
                        if(activeMode()=="bluetooth")mesh.setTargetDelay(ms) else lan.setTargetDelay(ms)
                        result.success(true)
                    }
                    "opus" -> {
                        val requested=call.argument<Boolean>("enabled") ?: false
                        val active=if(activeMode()=="bluetooth") mesh.setOpus(requested) else lan.setOpus(requested)
                        result.success(active)
                    }
                    "stopSharedAudio" -> {
                        check(isActive() && isHost()) { "Only the Host can stop shared playback" }
                        if(activeMode()=="bluetooth") {
                            mesh.setGlobalPlaybackState(false);mesh.stopSharedAudio()
                        } else {
                            lan.setGlobalPlaybackState(false);lan.stopSharedAudio()
                        }
                        startService(Intent(this,WaveMediaService::class.java).setAction(WaveMediaService.STOP))
                        result.success(state())
                    }
                    "internalMedia" -> {
                        check(!RoomCallHold.held) { "Room paused for WAVE Call" }
                        check(isActive() && isHost()) { "Start WAVE as Host to broadcast imported media" }
                        val enabled=call.argument<Boolean>("enabled") ?: true
                        if(activeMode()=="bluetooth")mesh.setInternalMedia(enabled)
                        else lan.setInternalMedia(enabled)
                        result.success(true)
                    }
                    "musicPermission" -> {
                        val perm=if(Build.VERSION.SDK_INT>=33)
                            Manifest.permission.READ_MEDIA_AUDIO
                        else if(Build.VERSION.SDK_INT>=23)
                            Manifest.permission.READ_EXTERNAL_STORAGE
                        else ""
                        if(perm.isEmpty() || checkSelfPermission(perm)==PackageManager.PERMISSION_GRANTED)
                            result.success(true)
                        else if(permissionResult!=null)
                            result.error("BUSY","Another Android permission dialog is open",null)
                        else { permissionResult=result;requestPermissions(arrayOf(perm),permissionReq) }
                    }
                    "musicLibrary" -> {
                        val perm=if(Build.VERSION.SDK_INT>=33) Manifest.permission.READ_MEDIA_AUDIO
                            else if(Build.VERSION.SDK_INT>=23) Manifest.permission.READ_EXTERNAL_STORAGE else ""
                        check(perm.isEmpty() || checkSelfPermission(perm)==PackageManager.PERMISSION_GRANTED) {
                            "Allow music library access first"
                        }
                        mediaIo.execute { try {val tracks=readMusicLibrary();runOnUiThread {result.success(tracks)}} catch(e:Exception){runOnUiThread {result.error("LIBRARY","Unable to read music. Check permission and retry.",null)}} }
                    }
                    "mediaFit" -> {
                        WaveMediaService.setFitMode(call.argument<String>("mode") ?: "fit")
                        result.success(true)
                    }
                    "mediaOpen" -> {
                        check(!RoomCallHold.held) { "Room paused for WAVE Call" }
                        val path=call.argument<String>("path")?:""
                        val kind=call.argument<String>("kind")?:""
                        check(kind=="audio" || kind=="video") { "Select Music or Video first" }
                        mediaIo.execute {
                            try {
                                validateMedia(path,kind)
                                runOnUiThread {
                                  try {
                                    val queueUris = call.argument<List<String>>("queueUris")
                                    val queueTitles = call.argument<List<String>>("queueTitles")
                                    val queueArtists = call.argument<List<String>>("queueArtists")
                                    val queueAlbums = call.argument<List<String>>("queueAlbums")
                                    val loadIntent = Intent(this,WaveMediaService::class.java)
                                        .setAction(WaveMediaService.LOAD)
                                        .putExtra("path",path)
                                        .putExtra("kind",kind)
                                        .putExtra("title",call.argument<String>("title")?:"Selected media")
                                        .putExtra("artist",call.argument<String>("artist")?:"")
                                    if (!queueUris.isNullOrEmpty() && queueTitles?.size == queueUris.size) {
                                        loadIntent.putStringArrayListExtra("queueUris", ArrayList(queueUris))
                                        loadIntent.putStringArrayListExtra("queueTitles", ArrayList(queueTitles))
                                        loadIntent.putStringArrayListExtra("queueArtists", ArrayList(queueArtists ?: emptyList()))
                                        loadIntent.putStringArrayListExtra("queueAlbums", ArrayList(queueAlbums ?: emptyList()))
                                        loadIntent.putExtra("queueIndex", call.argument<Int>("queueIndex") ?: 0)
                                    }
                                    startService(loadIntent)
                                    if(isActive() && isHost()) {
                                      if(activeMode()=="bluetooth") {mesh.mediaDiscontinuity();mesh.setInternalMedia(true)}
                                      else {lan.mediaDiscontinuity();lan.setInternalMedia(true)}
                                    }
                                    result.success(true)
                                  }catch(e:Exception){result.error("MEDIA","Could not open selected media",null)}
                                }
                            }catch(e:Exception){runOnUiThread {result.error("MEDIA",e.message?:"Unsupported file",null)}}
                        }
                    }

                    "mediaPlay" -> {
                        check(!RoomCallHold.held) { "Room paused for WAVE Call" }
                        if(isActive() && isHost()) {
                            if(activeMode()=="bluetooth")mesh.setInternalMedia(true)
                            else lan.setInternalMedia(true)
                        }
                        startService(Intent(this,WaveMediaService::class.java)
                        .setAction(WaveMediaService.PLAY))
                        if(isActive() && isHost()) {
                            if(activeMode()=="bluetooth")mesh.setGlobalPlaybackState(true)
                            else lan.setGlobalPlaybackState(true)
                        }
                        result.success(true)}
                    "mediaPause" -> {startService(Intent(this,WaveMediaService::class.java)
                        .setAction(WaveMediaService.PAUSE))
                        if(isActive() && isHost()) {
                            if(activeMode()=="bluetooth")mesh.setGlobalPlaybackState(false)
                            else lan.setGlobalPlaybackState(false)
                        }
                        result.success(true)}
                    "mediaVolume" -> {
                        val gain=(call.argument<Double>("volume")?:1.0).toFloat().coerceIn(0f,1f)
                        startService(Intent(this,WaveMediaService::class.java)
                            .setAction(WaveMediaService.VOLUME).putExtra("volume",gain))
                        result.success(true)
                    }
                    "mediaSpeed" -> {
                        val speed=(call.argument<Double>("speed")?:1.0).toFloat()
                        check(speed in 0.5f..2.0f) { "Unsupported speed" }
                        startService(Intent(this,WaveMediaService::class.java)
                            .setAction(WaveMediaService.SPEED).putExtra("speed",speed))
                        result.success(true)
                    }
                    "mediaSeek" -> {
                        // WaveMediaService's ExoPlayer onPositionDiscontinuity
                        // resets host+receiver timelines at the decoder seek boundary.
                        startService(Intent(this,WaveMediaService::class.java)
                        .setAction(WaveMediaService.SEEK)
                        .putExtra("position",call.argument<Int>("position")?.toLong()?:0L));result.success(true)}
                    "mediaStop" -> {
                        if(isActive() && isHost()) {
                            if(activeMode()=="bluetooth")mesh.mediaDiscontinuity() else lan.mediaDiscontinuity()
                        }
                        startService(Intent(this,WaveMediaService::class.java)
                        .setAction(WaveMediaService.STOP))
                        if(isActive() && isHost()) {
                            if(activeMode()=="bluetooth") {
                                mesh.setGlobalPlaybackState(false)
                                mesh.setInternalMedia(false)
                            } else {
                                lan.setGlobalPlaybackState(false)
                                lan.setInternalMedia(false)
                            }
                        }
                        result.success(true)}
                    "mediaState" -> result.success(WaveMediaService.instance?.snapshot()
                        ?:mapOf("initialized" to false,"isPlaying" to false))
                    "captureDeviceAudio"->{
                        check(isActive()){"Start an audio sharing session first"}
                        check(isHost()){"Only session Host may capture device audio"}
                        check(Build.VERSION.SDK_INT>=29){"Device playback capture requires Android 10+"}
                        check(projectionResult==null){"An audio capture permission dialog is already open"}
                        projectionResult=result
                        val mgr=getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
                        startActivityForResult(mgr.createScreenCaptureIntent(),projectionReq)
                    }
                    "appSettings"->{startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,Uri.parse("package:$packageName")));result.success(true)}
                    "wifiSettings"->{startActivity(Intent(Settings.ACTION_WIFI_SETTINGS));result.success(true)}
                    "hotspotSettings"->{startActivity(Intent(Settings.ACTION_WIRELESS_SETTINGS));result.success(true)}
                    "bluetoothSettings"->{startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS));result.success(true)}
                    else->result.notImplemented()
                }
            } catch(t:Throwable){result.error("WAVE_NATIVE",t.message?:t.javaClass.simpleName,null)}
        }
    }

    /** Prevent video-only files in Music and audio-only/image files in Video.
     * The picker extension is advisory; actual media tracks are validated here.
     */
    private fun validateMedia(path:String, kind:String) {
        val uri=Uri.parse(path)
        val isContent=uri.scheme=="content"
        if(!isContent) check(File(path).isFile) { "File unavailable or removed" }
        val retriever=MediaMetadataRetriever()
        try {
            if(isContent) retriever.setDataSource(this,uri)
            else retriever.setDataSource(path)
            val hasVideo=retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_VIDEO)=="yes"
            val hasAudio=retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO)=="yes"
            if(kind=="video") check(hasVideo) { "This file has no playable video track" }
            else check(hasAudio && !hasVideo) { "Select an audio-only music file" }
        } catch (e:IllegalStateException) { throw e }
        catch (e:Exception) { throw IllegalArgumentException("Unsupported or unreadable ${kind} file",e) }
        finally { try {retriever.release()}catch(_:Exception){} }
    }

    /** Query Android's accessible on-device music collection after user consent.
     * Never scrape all storage paths or request MANAGE_EXTERNAL_STORAGE.
     */
    private fun readMusicLibrary():List<Map<String,Any?>> {
        val tracks=mutableListOf<Map<String,Any?>>()
        val uri=MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        val columns = mutableListOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.TITLE,
            MediaStore.Audio.Media.ARTIST,
            MediaStore.Audio.Media.ALBUM,
            MediaStore.Audio.Media.DURATION
        )
        val folderColumn = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            MediaStore.MediaColumns.RELATIVE_PATH
        } else {
            MediaStore.MediaColumns.DATA
        }
        columns.add(folderColumn)
        contentResolver.query(uri,columns.toTypedArray(),"${MediaStore.Audio.Media.DURATION}>0",
            null,"${MediaStore.Audio.Media.TITLE} COLLATE NOCASE ASC")?.use {cursor->
            val idIndex=cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
            val titleIndex=cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.TITLE)
            val artistIndex=cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST)
            val albumIndex=cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM)
            val durationIndex=cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
            val folderIndex=cursor.getColumnIndex(folderColumn)
            while(cursor.moveToNext()) {
                val id=cursor.getLong(idIndex)
                val rawFolder=if(folderIndex>=0) cursor.getString(folderIndex).orEmpty() else ""
                val folder=if(Build.VERSION.SDK_INT>=Build.VERSION_CODES.Q) rawFolder.trimEnd('/')
                    else File(rawFolder).parentFile?.name ?: ""
                tracks.add(mapOf("uri" to ContentUris.withAppendedId(uri,id).toString(),
                    "title" to cursor.getString(titleIndex).orEmpty(),
                    "artist" to cursor.getString(artistIndex).orEmpty(),
                    "album" to cursor.getString(albumIndex).orEmpty(),
                    "folder" to folder,
                    "durationMs" to cursor.getLong(durationIndex)))
            }
        }
        return tracks
    }

    /** Current Android device IPv4 endpoint for the existing UDP LAN engine.
     * Exclude mobile data, VPN and loopback: they cannot join an offline LAN. */
    private fun usableLanAddress():String? = try {
        val nics=java.net.NetworkInterface.getNetworkInterfaces()
        var found:String?=null
        while(nics.hasMoreElements() && found==null){
            val nic=nics.nextElement()
            val name=nic.name.lowercase()
            if(!nic.isUp || nic.isLoopback || name.startsWith("rmnet") ||
               name.startsWith("pdp") || name.startsWith("tun") ||
               name.startsWith("clat") || name.startsWith("v4-"))continue
            val ips=nic.inetAddresses
            while(ips.hasMoreElements()){
                val ip=ips.nextElement()
                if(ip is java.net.Inet4Address && ip.isSiteLocalAddress &&
                   !ip.isLoopbackAddress){found=ip.hostAddress;break}
            }
        }
        found
    }catch(_:Exception){null}

    private fun isActive()=mesh.isRunning()||lan.isRunning()
    private fun isHost():Boolean = (state()["host"] as? Boolean)==true
    private fun state():Map<String,Any?> {
        val current = activeMode()
        val base = when(current){
            "bluetooth" -> mesh.state()
            "wifi", "hotspot" -> lan.state()
            else -> mapOf("running" to false, "connected" to 0)
        }
        return base + mapOf(
            "callRoomHeld" to (RoomCallHold.held && current.isNotEmpty()),
            "callOwnsRoomAudio" to RoomCallHold.inCall,
            "mode" to current,
            "feature" to (if(current.isNotEmpty()) sessionPrefs.getString("feature", "audio") else ""),
            "sessionName" to (base["sessionName"] ?: if(current.isNotEmpty()) sessionPrefs.getString("sessionName", "WAVE Room") else ""),
            "startedAt" to sessionPrefs.getLong("startedAt",System.currentTimeMillis())
        )
    }
    private fun push(){if(sink!=null)sink?.success(state())}
    private fun requiredPermissions(bluetooth:Boolean, needsMic:Boolean):List<String> = buildList {
        if(needsMic) add(Manifest.permission.RECORD_AUDIO)
        if (bluetooth && Build.VERSION.SDK_INT >= 31) {
            add(Manifest.permission.BLUETOOTH_CONNECT)
            add(Manifest.permission.BLUETOOTH_SCAN)
            add(Manifest.permission.BLUETOOTH_ADVERTISE)
        } else if (bluetooth) add(Manifest.permission.ACCESS_FINE_LOCATION)
    }

    override fun onActivityResult(requestCode:Int,resultCode:Int,data:Intent?){
        super.onActivityResult(requestCode,resultCode,data)
        if(requestCode!=projectionReq)return
        val reply=projectionResult;projectionResult=null
        if(resultCode!=Activity.RESULT_OK || data==null){reply?.error("CANCELLED","Screen/audio capture permission denied",null);return}
        try {
            MeshForegroundService.instance?.enableMediaProjection()
                ?:error("Foreground service not running")
            val mgr=getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
            val projection=mgr.getMediaProjection(resultCode,data) ?: error("Android could not start audio capture")
            if (RoomCallHold.held) {
                projection.stop()
                error("Room paused for WAVE Call")
            }
            if(activeMode()=="bluetooth")mesh.setDeviceAudio(projection) else lan.setDeviceAudio(projection)
            reply?.success(true)
        }catch(t:Throwable){reply?.error("CAPTURE",t.message?:"Could not capture device audio",null)}
    }
    override fun onRequestPermissionsResult(requestCode:Int,permissions:Array<out String>,grantResults:IntArray){
        super.onRequestPermissionsResult(requestCode,permissions,grantResults)
        if(requestCode==permissionReq){permissionResult?.success(grantResults.isNotEmpty()&&grantResults.all{it==PackageManager.PERMISSION_GRANTED});permissionResult=null}
    }
    override fun onDestroy(){
        callTranslatedAudioPlayer?.stop()
        callTranslatedAudioPlayer = null
        callAudioEventSink = null
        nearby.close()
        mediaIo.shutdown()
        meshObserver?.let{MeshRuntime.unobserve(it)}
        lanObserver?.let{LanRuntime.unobserve(it)}
        meshObserver=null
        lanObserver=null
        sink=null
        activeCallActionChannel = null
        callActionChannel = null
        super.onDestroy()
    }
}
