package com.x10think.wave

import android.content.Intent
import android.app.PendingIntent
import android.net.Uri
import android.media.MediaMetadataRetriever
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.view.View
import android.view.LayoutInflater
import android.content.Context
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Notification
import android.os.Build
import android.content.res.Resources
import android.os.SystemClock
import android.os.Handler
import android.widget.FrameLayout
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import androidx.media3.common.util.UnstableApi
import androidx.media3.ui.AspectRatioFrameLayout
import java.nio.ByteBuffer
import androidx.media3.session.MediaSession
import androidx.media3.session.DefaultMediaNotificationProvider
import androidx.media3.session.MediaSessionService
import androidx.media3.session.MediaSession.ControllerInfo
import androidx.media3.ui.PlayerView
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import io.flutter.plugin.common.StandardMessageCodec
import java.io.File
import java.lang.ref.WeakReference
import java.util.concurrent.atomic.AtomicLong

/** Media3 player owned by Android Service, not by a Flutter route. Activity navigation
 * and screen lock do not automatically dispose it. Force-stop / process kill cannot
 * guarantee continuity; external MediaProjection consent is also not restorable.
 */
@androidx.annotation.OptIn(UnstableApi::class)
class WaveMediaService : MediaSessionService() {
    companion object {
        const val LOAD = "wave.media.LOAD"
        const val PLAY = "wave.media.PLAY"
        const val PAUSE = "wave.media.PAUSE"
        const val SEEK = "wave.media.SEEK"
        const val SPEED = "wave.media.SPEED"
        const val VOLUME = "wave.media.VOLUME"
        const val STOP = "wave.media.STOP"
        @Volatile var instance: WaveMediaService? = null
            private set
        private val views = mutableListOf<WeakReference<PlayerView>>()
        @Volatile private var fitMode = AspectRatioFrameLayout.RESIZE_MODE_FIT
        // Media3 ExoPlayer renders video to a single Surface. Binding a player to
        // both the inline PlayerView and fullscreen PlayerView can steal the
        // Surface during seeking/route transitions and leave a black/glitched view.
        // The newest visible Flutter platform view owns the player exclusively.
        fun addView(view: PlayerView) {
            synchronized(views) {
                views.removeAll { it.get() == null || it.get() === view }
                val previous=views.lastOrNull()?.get()
                views.add(WeakReference(view))
                view.resizeMode = fitMode
                val active=instance?.player
                if (active != null) PlayerView.switchTargetView(active,previous,view)
                else previous?.player = null
            }
        }
        fun removeView(view: PlayerView) {
            synchronized(views) {
                views.removeAll { it.get() == null || it.get() === view }
                val previous=views.lastOrNull()?.get()
                previous?.resizeMode = fitMode
                val active=instance?.player
                if(active!=null && view.player===active)
                    PlayerView.switchTargetView(active,view,previous)
                else view.player = null
            }
        }
        fun setFitMode(mode: String) {
            fitMode = when(mode){
                "fill" -> AspectRatioFrameLayout.RESIZE_MODE_FILL
                "zoom" -> AspectRatioFrameLayout.RESIZE_MODE_ZOOM
                else -> AspectRatioFrameLayout.RESIZE_MODE_FIT
            }
            synchronized(views){views.forEach { it.get()?.resizeMode=fitMode }}
        }
        private fun rebind(player: Player?) {
            synchronized(views) {
                views.removeAll { it.get() == null }
                // Rebind to exactly one active video Surface (even on Activity
                // recreation). Never assign ExoPlayer to several PlayerViews.
                views.forEach { it.get()?.player = null }
                views.lastOrNull()?.get()?.player = player
            }
        }
    }
    @Volatile private var videoAnchor: Pair<Long, Long>? = null
    private var session: MediaSession? = null
    lateinit var player: ExoPlayer
        private set
    private var loadedPath = ""
    private var mediaKind="audio"
    private var mediaTitle="Selected media"
    private var mediaArtist=""
    private var playbackError=""
    private var preparedOnce = false
    private var mediaStopped = true
    private var mediaAudioManager: AudioManager? = null
    @Volatile private var mediaRouteCallbackRegistered = false
    private val mediaRouteChangeCount = AtomicLong(0L)
    private val mediaRouteCallback = object : AudioDeviceCallback() {
        override fun onAudioDevicesAdded(addedDevices: Array<out AudioDeviceInfo>) = reportMediaRouteChange()
        override fun onAudioDevicesRemoved(removedDevices: Array<out AudioDeviceInfo>) = reportMediaRouteChange()
    }

    private fun registerMediaRouteObserver() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M || mediaRouteCallbackRegistered) return
        try {
            mediaAudioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            mediaAudioManager?.registerAudioDeviceCallback(mediaRouteCallback, Handler(mainLooper))
            mediaRouteCallbackRegistered = true
        } catch (_: Exception) { }
    }

    private fun reportMediaRouteChange() {
        Handler(mainLooper).postDelayed({
            mediaRouteChangeCount.incrementAndGet()
            val outputs = try {
                mediaAudioManager?.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
                    ?.sortedBy { it.id }?.joinToString(",") { "${it.id}:${it.type}" } ?: "unknown"
            } catch (_: Exception) { "unknown" }
            if (::player.isInitialized) {
                // Media3 owns this local output AudioTrack and performs Android
                // route hand-off. Do not seek/restart the shared media timeline.
                android.util.Log.i("WAVE_MEDIA_ROUTE",
                    "route_changed outputs=$outputs playWhenReady=${player.playWhenReady} positionMs=${player.currentPosition}")
            }
        }, 200L)
    }

    private fun unregisterMediaRouteObserver() {
        if (!mediaRouteCallbackRegistered) return
        try { mediaAudioManager?.unregisterAudioDeviceCallback(mediaRouteCallback) } catch (_: Exception) { }
        mediaRouteCallbackRegistered = false
        mediaAudioManager = null
    }
    private fun isAudioShareSessionActive(): Boolean {
        val prefs = getSharedPreferences("wave_active_session", Context.MODE_PRIVATE)
        if (prefs.getString("feature", "") != "audio") return false
        return LanRuntime.get(this).isRunning() || MeshRuntime.get(this).isRunning()
    }

    private fun syncSharedPlayback() {
        val playing=player.isPlaying
        val lan=LanRuntime.get(this);val mesh=MeshRuntime.get(this)
        if(lan.isRunning() && lan.state()["host"]==true && lan.state()["captureSource"]=="internalMedia")lan.setGlobalPlaybackState(playing)
        if(mesh.isRunning() && mesh.state()["host"]==true && mesh.state()["captureSource"]=="internalMedia")mesh.setGlobalPlaybackState(playing)
    }

    override fun onCreate() {
        super.onCreate()
        registerMediaRouteObserver()
        // MediaSessionService supplies Android's native media-style shade and lock-screen player.
        // WAVE branding is represented by a dedicated monochrome notification icon; Android
        // still controls the exact compact media-player / status-bar presentation.
        if (Build.VERSION.SDK_INT >= 26) {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.createNotificationChannel(NotificationChannel(
                "wave_audio_media", getString(R.string.wave_media_notification_channel_name),
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "WAVE Audio Share lock-screen media controls"
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                setShowBadge(false)
            })
        }
        val waveMediaNotification = object : DefaultMediaNotificationProvider(
            this,
            DefaultMediaNotificationProvider.NotificationIdProvider { _ -> DefaultMediaNotificationProvider.DEFAULT_NOTIFICATION_ID },
            "wave_audio_media",
            R.string.wave_media_notification_channel_name,
        ) {
            override fun getNotificationContentTitle(metadata: MediaMetadata): CharSequence =
                if (isAudioShareSessionActive()) "WAVE · Audio Share"
                else metadata.title?.takeIf { it.isNotBlank() } ?: "WAVE Music"

            override fun getNotificationContentText(metadata: MediaMetadata): CharSequence {
                val title = metadata.title?.toString()?.takeIf { it.isNotBlank() }
                val artist = metadata.artist?.toString()?.takeIf { it.isNotBlank() }
                return if (isAudioShareSessionActive()) {
                    listOfNotNull(title, artist).joinToString(" · ").ifBlank { "LIVE · Audio Share" }
                } else artist ?: "WAVE Media Player"
            }
        }.apply {
            setSmallIcon(R.drawable.wave_notification_audio)
        }
        setMediaNotificationProvider(waveMediaNotification)
        // Direct PCM tap for imported movies/music. Does not depend on MediaProjection,
        // and never carries movie video to receivers.
        val rendererFactory=object:DefaultRenderersFactory(this){
            override fun buildAudioSink(context:Context, enableFloatOutput:Boolean,
                                        enableAudioOutputPlaybackParams:Boolean): AudioSink {
                val delegate = DefaultAudioSink.Builder(context).build()
                return object : androidx.media3.exoplayer.audio.ForwardingAudioSink(delegate) {
                    private var rate = 0
                    private var channels = 0
                    private var pcm16 = false
                    private var streamOffsetUs = 0L
                    private var firstPosition = 0
                    private var pending: ByteBuffer? = null

                    override fun setOutputStreamOffsetUs(offsetUs: Long) {
                        super.setOutputStreamOffsetUs(offsetUs)
                        streamOffsetUs = offsetUs
                    }

                    override fun configure(format: androidx.media3.common.Format, size: Int, outputChannels: IntArray?) {
                        super.configure(format, size, outputChannels)
                        rate = format.sampleRate
                        channels = format.channelCount
                        pcm16 = format.pcmEncoding == C.ENCODING_PCM_16BIT && rate > 0 && channels > 0
                        WaveInternalMediaTap.setInputFormat(rate, channels, format.pcmEncoding)
                        pending = null
                    }

                    override fun flush() {
                        super.flush()
                        pending = null
                        videoAnchor = null
                        WaveInternalMediaTap.reset()
                    }

                    override fun handleBuffer(buffer: ByteBuffer, presentationTimeUs: Long, count: Int): Boolean {
                        if (pending !== buffer) {
                            pending = buffer
                            firstPosition = buffer.position()
                        }
                        val start = buffer.position()
                        val slice = buffer.duplicate()
                        val consumed = super.handleBuffer(buffer, presentationTimeUs, count)
                        val end = buffer.position()
                        if (pcm16 && end > start && WaveInternalMediaTap.attached()) {
                            val pts = presentationTimeUs + (start - firstPosition).toLong() * 1_000_000 / (2 * channels * rate)
                            val now = SystemClock.elapsedRealtimeNanos()
                            val speed = playbackParameters.speed.toDouble().coerceIn(0.5, 2.0)
                            val video = videoAnchor
                            val audioPosition = getCurrentPositionUs(false)
                            val videoDelta = video?.let { pts - streamOffsetUs - it.first }
                            val target = when {
                                video != null && videoDelta != null && now - video.second in -100_000_000L..300_000_000L &&
                                    videoDelta in -500_000L..700_000L ->
                                    video.second + (videoDelta * 1000 / speed).toLong()
                                audioPosition != AudioSink.CURRENT_POSITION_NOT_SET && pts - audioPosition in -500_000L..700_000L ->
                                    now + ((pts - audioPosition) * 1000 / speed).toLong()
                                else -> now + 160_000_000L
                            }
                            slice.limit(end)
                            WaveInternalMediaTap.takeBuffer(slice, target)
                        }
                        if (consumed) pending = null
                        return consumed
                    }
                }
            }
        }
        player = ExoPlayer.Builder(this,rendererFactory)
            .setAudioAttributes(AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MUSIC).build(),true)
            .setHandleAudioBecomingNoisy(true).build()
        player.setVideoFrameMetadataListener { ptsUs, releaseNs, _, _ ->
            videoAnchor = ptsUs to (releaseNs + (SystemClock.elapsedRealtimeNanos() - System.nanoTime()))
        }
        player.addListener(object:Player.Listener {
            override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
                if (playWhenReady && RoomCallHold.held) player.pause()
            }

            override fun onPlaybackParametersChanged(parameters: androidx.media3.common.PlaybackParameters) {
                videoAnchor = null
                WaveInternalMediaTap.setSpeed(parameters.speed)
                resetSharedTimeline()
            }
            override fun onIsPlayingChanged(isPlaying:Boolean){ if (!isPlaying) { videoAnchor = null; resetSharedTimeline() }; syncSharedPlayback() }
            override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) {
                if (mediaItem != null) {
                    mediaTitle = mediaItem.mediaMetadata.title?.toString() ?: mediaTitle
                    mediaArtist = mediaItem.mediaMetadata.artist?.toString() ?: mediaArtist
                    loadedPath = mediaItem.localConfiguration?.uri?.toString() ?: loadedPath
                    mediaStopped = false
                }
            }
            override fun onPlaybackStateChanged(playbackState:Int){
                if (playbackState == Player.STATE_READY) preparedOnce = true
                syncSharedPlayback()
            }
            override fun onPositionDiscontinuity(
                oldPosition: Player.PositionInfo, newPosition: Player.PositionInfo, reason: Int
            ) {
                // ExoPlayer seek actually changed the decoder timeline NOW.
                // Do not create a fresh transport epoch earlier in MainActivity:
                // queued pre-seek PCM could otherwise leak into the new epoch.
                if (reason == Player.DISCONTINUITY_REASON_SEEK ||
                    reason == Player.DISCONTINUITY_REASON_AUTO_TRANSITION) {
                    videoAnchor = null
                    resetSharedTimeline()
                }
            }
            override fun onPlayerError(error:PlaybackException){playbackError="Playback failed. Try another file or reopen this file.";syncSharedPlayback()}
        })
        val openPlayer = PendingIntent.getActivity(
            this,
            91,
            Intent(this, MainActivity::class.java)
                .putExtra("wave_open_music_player", true)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        session = MediaSession.Builder(this, player)
            .setSessionActivity(openPlayer)
            .build()
        instance = this
        rebind(player)
    }

    private fun resetSharedTimeline() {
                    WaveInternalMediaTap.reset()
                    val lan=LanRuntime.get(this)
                    if (lan.isRunning() && lan.state()["host"]==true &&
                        lan.state()["captureSource"]=="internalMedia") lan.mediaDiscontinuity()
                    val mesh=MeshRuntime.get(this)
                    if (mesh.isRunning() && mesh.state()["host"]==true &&
                        mesh.state()["captureSource"]=="internalMedia") mesh.mediaDiscontinuity()
    }

    override fun onGetSession(controllerInfo: ControllerInfo): MediaSession? = session

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val result = super.onStartCommand(intent, flags, startId)
        when(intent?.action) {
            LOAD -> {
                val path = intent.getStringExtra("path") ?: ""
                val uri=Uri.parse(path)
                val isContent=uri.scheme=="content"
                val file=if(isContent)null else File(path)
                if (path.isNotEmpty() && (isContent || (file?.isFile == true && file.canRead()))) {
                    player.pause()
                    playbackError=""
                    preparedOnce=false
                    mediaKind=intent.getStringExtra("kind")?:"audio"
                    mediaTitle=intent.getStringExtra("title")?:"Selected media"
                    mediaArtist=intent.getStringExtra("artist").orEmpty()
                    loadedPath = path
                    mediaStopped = false
                    val queueUris=intent.getStringArrayListExtra("queueUris")
                    val queueTitles=intent.getStringArrayListExtra("queueTitles")
                    val queueArtists=intent.getStringArrayListExtra("queueArtists")
                    val queueAlbums=intent.getStringArrayListExtra("queueAlbums")
                    if (mediaKind=="audio" && !queueUris.isNullOrEmpty() &&
                        queueTitles?.size==queueUris.size) {
                        val items=queueUris.mapIndexed { index, rawUri ->
                            val title=queueTitles[index]
                            val artist=queueArtists?.getOrNull(index).orEmpty()
                            val album=queueAlbums?.getOrNull(index).orEmpty()
                            MediaItem.Builder()
                                .setMediaId(rawUri)
                                .setUri(Uri.parse(rawUri))
                                .setMediaMetadata(MediaMetadata.Builder()
                                    .setTitle(title)
                                    .setArtist(artist)
                                    .setAlbumTitle(album)
                                    .build())
                                .build()
                        }
                        val startIndex=intent.getIntExtra("queueIndex",0).coerceIn(0,items.lastIndex)
                        mediaTitle=queueTitles[startIndex]
                        mediaArtist=queueArtists?.getOrNull(startIndex).orEmpty()
                        loadedPath=queueUris[startIndex]
                        player.setMediaItems(items,startIndex,0L)
                    } else {
                        val metadata=MediaMetadata.Builder()
                            .setTitle(mediaTitle)
                            .setArtist(mediaArtist)
                            .build()
                        val item=MediaItem.Builder()
                            .setMediaId(path)
                            .setUri(if(isContent) uri else Uri.fromFile(file!!))
                            .setMediaMetadata(metadata)
                            .build()
                        player.setMediaItem(item)
                    }
                    player.prepare()
                    requestEmbeddedArtwork(loadedPath)
                    getSharedPreferences("wave_media",MODE_PRIVATE).edit()
                        .putString("path",loadedPath).apply()
                }
            }
            PLAY -> if(!RoomCallHold.held && player.mediaItemCount>0) { mediaStopped=false; player.play() }
            PAUSE -> player.pause()
            SEEK -> player.seekTo((intent.getLongExtra("position",0L)).coerceAtLeast(0))
            VOLUME -> {
                val manager = getSystemService(Context.AUDIO_SERVICE) as android.media.AudioManager
                val stream = android.media.AudioManager.STREAM_MUSIC
                val scale = manager.getStreamMaxVolume(stream)
                val level = Math.round(intent.getFloatExtra("volume", 1f).coerceIn(0f, 1f) * scale)
                if (!manager.isVolumeFixed) manager.setStreamVolume(stream, level, 0)
            }
            SPEED -> player.setPlaybackSpeed(intent.getFloatExtra("speed",1f).coerceIn(0.5f,2f))
            STOP -> {
                mediaStopped=true
                player.pause()
                player.clearMediaItems()
                loadedPath = ""
                mediaTitle = "Selected media"
                mediaArtist = ""
                WaveInternalMediaTap.setSink(null)
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
            }
        }
        return if(intent?.action==STOP) START_NOT_STICKY else result
    }

    fun snapshot(): Map<String,Any> = mapOf(
        "initialized" to (preparedOnce && player.mediaItemCount>0 && player.playbackState!=Player.STATE_IDLE),
        "isPlaying" to player.isPlaying,
        "durationMs" to player.duration.coerceAtLeast(0),
        "positionMs" to player.currentPosition.coerceAtLeast(0),
        "width" to (player.videoSize.width), "height" to (player.videoSize.height),
        "file" to loadedPath,"kind" to mediaKind,"title" to mediaTitle,
        "artist" to mediaArtist,"stopped" to mediaStopped,
        "error" to playbackError,"buffering" to (player.playbackState==Player.STATE_BUFFERING),
        "speed" to player.playbackParameters.speed.toDouble(),
        "localVolume" to (getSystemService(Context.AUDIO_SERVICE) as android.media.AudioManager).let {
            val stream = android.media.AudioManager.STREAM_MUSIC
            it.getStreamVolume(stream).toDouble() / it.getStreamMaxVolume(stream).coerceAtLeast(1)
        },
        "tappedFrames" to WaveInternalMediaTap.frameCount(),
        "mediaTapQueueDepth" to WaveInternalMediaTap.pendingBufferCount(),
        "mediaTapInputDrops" to WaveInternalMediaTap.droppedInputBuffers(),
        "mediaTapStaleDrops" to WaveInternalMediaTap.staleInputBuffers(),
        "mediaTapProcessedBuffers" to WaveInternalMediaTap.processedInputBuffers(),
        "mediaTapPeakQueueDepth" to WaveInternalMediaTap.peakInputQueueDepth(),
        "mediaTapMaxQueueAgeMs" to WaveInternalMediaTap.maxInputQueueAgeMs(),
        "mediaRouteChangeCount" to mediaRouteChangeCount.get()
    )
    private fun requestEmbeddedArtwork(path: String) {
        // Artwork extraction is kept off the main/audio callback thread.
        Thread({
            var bytes: ByteArray? = null
            val retriever = MediaMetadataRetriever()
            try {
                val uri = Uri.parse(path)
                if (uri.scheme == "content") retriever.setDataSource(this, uri)
                else retriever.setDataSource(path)
                bytes = retriever.embeddedPicture
            } catch (_: Exception) {
            } finally {
                try { retriever.release() } catch (_: Exception) {}
            }
            val artwork = bytes ?: return@Thread
            android.os.Handler(mainLooper).post {
                if (loadedPath != path || player.mediaItemCount == 0) return@post
                val index = player.currentMediaItemIndex
                if (index < 0) return@post
                val current = player.getMediaItemAt(index)
                val metadata = MediaMetadata.Builder()
                    .setTitle(current.mediaMetadata.title ?: mediaTitle)
                    .setArtist(current.mediaMetadata.artist ?: mediaArtist)
                    .setArtworkData(artwork, MediaMetadata.PICTURE_TYPE_FRONT_COVER)
                    .build()
                player.replaceMediaItem(index, current.buildUpon().setMediaMetadata(metadata).build())
            }
        }, "wave-artwork-metadata").start()
    }

    override fun onTaskRemoved(rootIntent:Intent?) {
        if (::player.isInitialized) {
            player.pause()
            WaveInternalMediaTap.setSink(null)
            stopSelf()
        }
        super.onTaskRemoved(rootIntent)
    }
    override fun onDestroy() {
        unregisterMediaRouteObserver()
        rebind(null)
        session?.release();session=null
        WaveInternalMediaTap.setSink(null)
        player.release()
        instance=null
        super.onDestroy()
    }
}

@androidx.annotation.OptIn(UnstableApi::class)
internal class WaveVideoViewFactory : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val root = FrameLayout(context)
        // Flutter AndroidView is itself a platform view. Nesting a SurfaceView
        // in it can leave the fullscreen surface black on some Android GPUs.
        // XML explicitly requests Media3's TextureView-based video target.
        val video = LayoutInflater.from(context).inflate(
            R.layout.wave_native_video_surface, root, false) as PlayerView
        video.keepScreenOn = true
        root.addView(video)
        WaveMediaService.addView(video)
        return object: PlatformView {
            override fun getView(): View = root
            override fun dispose() { WaveMediaService.removeView(video);root.removeView(video) }
        }
    }
}
