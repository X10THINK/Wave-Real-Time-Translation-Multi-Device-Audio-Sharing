package com.x10think.wave

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.AudioTimestamp
import android.media.AudioTrack
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import java.util.ArrayDeque
import kotlin.math.max

/**
 * One 24 kHz mono PCM16 AudioTrack for one translated WAVE call.
 *
 * Uses the Call-specific PCM AudioTrack helper and owns an independent
 * duration-bounded queue. It does not use or alter Audio Share capture,
 * playback, LAN/Mesh packet transport, sequence numbers, or session state.
 */
internal class CallTranslatedAudioPlayer(
    context: Context,
    private val onEvent: (Map<String, Any?>) -> Unit,
) {
    private val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val routeHandler = Handler(Looper.getMainLooper())
    @Volatile private var routeCallbackRegistered = false
    @Volatile private var outputRouteFingerprint = ""
    private val routeCallback = object : AudioDeviceCallback() {
        override fun onAudioDevicesAdded(addedDevices: Array<out AudioDeviceInfo>) = reportRouteChange()
        override fun onAudioDevicesRemoved(removedDevices: Array<out AudioDeviceInfo>) = reportRouteChange()
    }
    companion object {
        private const val SAMPLE_RATE_HZ = 24_000
        private const val TRACK_BUFFER_MS = 120
    }

    private val lock = Object()
    private val queue = ArrayDeque<ByteArray>()
    private var policy = CallPcmQueuePolicy()
    private var track: AudioTrack? = null
    private var writerThread: Thread? = null
    @Volatile private var running = false
    private var prebufferMs = 120
    private var queuedBytes = 0L
    private var inFlightBytes = 0L
    private var peakPendingBytes = 0L
    private var writtenFrames = 0L
    private var firstPacketAtNs = 0L
    private var firstPacketToPlaybackMs: Int? = null
    private var playbackCommandAtNs: Long? = null
    private var queueUnderrunCount = 0
    private var underrunActive = false

    fun start(prebufferMs: Int = 120, maxPendingMs: Int = 320): Map<String, Any?> {
        require(prebufferMs in 120..160) { "Startup prebuffer must be 120–160 ms" }
        val nextPolicy = CallPcmQueuePolicy(SAMPLE_RATE_HZ, maxPendingMs)
        val created = Pcm16AudioTrackIO.createLowLatencyMonoTrack(
            sampleRateHz = SAMPLE_RATE_HZ,
            usage = AudioAttributes.USAGE_VOICE_COMMUNICATION,
            bufferDurationMs = TRACK_BUFFER_MS,
        )
        synchronized(lock) {
            if (running) {
                created.release()
                error("Translated call player is already running")
            }
            policy = nextPolicy
            this.prebufferMs = prebufferMs
            track = created
            registerRouteCallback()
            queue.clear()
            queuedBytes = 0L
            inFlightBytes = 0L
            peakPendingBytes = 0L
            writtenFrames = 0L
            firstPacketAtNs = 0L
            firstPacketToPlaybackMs = null
            playbackCommandAtNs = null
            queueUnderrunCount = 0
            underrunActive = false
            running = true
            writerThread = Thread({ writerLoop(created) }, "WaveCallTranslatedPcm").apply {
                start()
            }
        }
        return metrics()
    }

    private fun routeFingerprint(): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return "legacy"
        val available = try {
            audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
                .sortedBy { it.id }.joinToString(",") { "${it.id}:${it.type}" }
        } catch (_: Exception) { "unknown" }
        val active = try { track?.routedDevice?.let { "${it.id}:${it.type}" } ?: "none" }
            catch (_: Exception) { "unknown" }
        return "$active|$available"
    }

    private fun registerRouteCallback() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M || routeCallbackRegistered) return
        try {
            outputRouteFingerprint = routeFingerprint()
            audioManager.registerAudioDeviceCallback(routeCallback, routeHandler)
            routeCallbackRegistered = true
        } catch (_: Exception) { }
    }

    private fun unregisterRouteCallback() {
        if (!routeCallbackRegistered) return
        try { audioManager.unregisterAudioDeviceCallback(routeCallback) } catch (_: Exception) { }
        routeCallbackRegistered = false
    }

    private fun reportRouteChange() {
        routeHandler.postDelayed({
            val next = routeFingerprint()
            if (next == outputRouteFingerprint) return@postDelayed
            outputRouteFingerprint = next
            // AudioTrack follows Android's selected communication route. Clear
            // any preferred-device pin so a newly connected/disconnected earbud
            // can be selected by the OS without ending the call or its queue.
            try { track?.setPreferredDevice(null) } catch (_: Exception) { }
            emit("audio_route_changed", metrics() + mapOf("route_fingerprint" to next))
        }, 200L)
    }

    /** Returns false only for bounded-queue backpressure; it never drops PCM. */
    fun enqueue(pcm: ByteArray): Boolean {
        require(pcm.isNotEmpty() && pcm.size % 2 == 0 && pcm.size <= 960) {
            "Translated call PCM must be at most 20 ms of mono PCM16"
        }
        synchronized(lock) {
            check(running) { "Translated call player is not running" }
            val pending = pendingBytesLocked()
            if (!policy.canAccept(pending, pcm.size)) return false
            queue.addLast(pcm.copyOf())
            queuedBytes += pcm.size
            if (firstPacketAtNs == 0L) firstPacketAtNs = System.nanoTime()
            underrunActive = false
            peakPendingBytes = max(peakPendingBytes, pendingBytesLocked())
            lock.notifyAll()
            return true
        }
    }

    private fun pendingTrackBytesLocked(): Long {
        val current = track ?: return 0L
        val playedFrames = try {
            current.playbackHeadPosition.toLong() and 0xffff_ffffL
        } catch (_: Exception) {
            writtenFrames
        }
        return (writtenFrames - playedFrames).coerceAtLeast(0L) * 2L
    }

    private fun pendingBytesLocked(): Long =
        queuedBytes + inFlightBytes + pendingTrackBytesLocked()

    private fun writerLoop(output: AudioTrack) {
        Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO)
        val startupBytes = SAMPLE_RATE_HZ.toLong() * 2L * prebufferMs / 1_000L
        var playbackStarted = false
        while (running) {
            var next: ByteArray? = null
            var emitUnderrun = false
            synchronized(lock) {
                while (running) {
                    val readyToPlay = playbackStarted || queuedBytes >= startupBytes
                    if (queue.isNotEmpty() && readyToPlay) break
                    if (playbackStarted && queue.isEmpty()) {
                        if (pendingTrackBytesLocked() > 0L) {
                            try { lock.wait(10L) } catch (_: InterruptedException) {
                                if (!running) break
                            }
                        } else {
                            try { lock.wait(35L) } catch (_: InterruptedException) {
                                if (!running) break
                            }
                            if (running && queue.isEmpty() &&
                                pendingTrackBytesLocked() == 0L && !underrunActive) {
                                queueUnderrunCount++
                                underrunActive = true
                                emitUnderrun = true
                                break
                            }
                        }
                    } else {
                        try { lock.wait(10L) } catch (_: InterruptedException) {
                            if (!running) break
                        }
                    }
                }
                if (running && !emitUnderrun && queue.isNotEmpty() &&
                    (playbackStarted || queuedBytes >= startupBytes)) {
                    val frame = queue.removeFirst()
                    next = frame
                    queuedBytes -= frame.size
                    inFlightBytes += frame.size
                }
            }

            if (emitUnderrun) {
                emit("queue_underrun", metrics())
                continue
            }
            val pcm = next ?: continue
            if (!playbackStarted) {
                try {
                    // One play() call per call. New chunks never restart/flush the track.
                    output.play()
                    playbackStarted = true
                    synchronized(lock) { playbackCommandAtNs = System.nanoTime() }
                } catch (error: Exception) {
                    synchronized(lock) {
                        inFlightBytes = (inFlightBytes - pcm.size).coerceAtLeast(0L)
                        running = false
                        lock.notifyAll()
                    }
                    emit("playback_error", mapOf("error_type" to error.javaClass.simpleName))
                    break
                }
            }

            val written = Pcm16AudioTrackIO.writeFully(output, pcm)
            synchronized(lock) {
                inFlightBytes = (inFlightBytes - pcm.size).coerceAtLeast(0L)
                if (written) writtenFrames += pcm.size / 2L
                lock.notifyAll()
            }
            if (!written) {
                emit("playback_error", mapOf("error_type" to "AudioTrackWriteFailure"))
                synchronized(lock) { running = false; lock.notifyAll() }
                break
            }
            reportFirstSpeakerPresentation(output)
        }
    }

    /** Uses AudioTimestamp, not AudioTrack.play() acceptance, as speaker timing. */
    private fun reportFirstSpeakerPresentation(output: AudioTrack) {
        synchronized(lock) {
            if (firstPacketToPlaybackMs != null || firstPacketAtNs == 0L) return
        }
        val timestamp = AudioTimestamp()
        val timestampAvailable = try { output.getTimestamp(timestamp) } catch (_: Exception) { false }
        if (!timestampAvailable || timestamp.framePosition <= 0L) return
        val streamStartNs = timestamp.nanoTime -
            (timestamp.framePosition * 1_000_000_000L / SAMPLE_RATE_HZ)
        val firstPacketAt = synchronized(lock) { firstPacketAtNs }
        val measuredMs = ((streamStartNs - firstPacketAt) / 1_000_000L).toInt()
        if (measuredMs < 0 || measuredMs > 30_000) return
        val snapshot: Map<String, Any?>
        synchronized(lock) {
            if (firstPacketToPlaybackMs != null) return
            firstPacketToPlaybackMs = measuredMs
            snapshot = metricsLocked()
        }
        emit("first_audio_presented", snapshot + mapOf(
            "first_packet_to_playback_ms" to measuredMs,
            "measurement" to "AudioTimestamp_estimated_speaker_presentation",
        ))
    }

    fun metrics(): Map<String, Any?> = synchronized(lock) { metricsLocked() }

    private fun metricsLocked(): Map<String, Any?> {
        val pendingBytes = pendingBytesLocked()
        val trackUnderruns = try { track?.underrunCount ?: 0 } catch (_: Exception) { 0 }
        return mapOf(
            "pending_audio_ms" to policy.pendingMs(pendingBytes),
            "peak_pending_audio_ms" to policy.pendingMs(peakPendingBytes),
            "underrun_count" to max(queueUnderrunCount, trackUnderruns),
            "queue_underrun_count" to queueUnderrunCount,
            "audio_track_underrun_count" to trackUnderruns,
            "first_packet_to_playback_ms" to firstPacketToPlaybackMs,
            "speaker_timing_available" to (firstPacketToPlaybackMs != null),
            "playback_started" to (playbackCommandAtNs != null),
        )
    }

    private fun emit(type: String, details: Map<String, Any?>) {
        try { onEvent(details + mapOf("type" to type)) } catch (_: Exception) { }
    }

    fun stop(): Map<String, Any?> {
        val snapshot = metrics()
        val output: AudioTrack?
        val thread: Thread?
        synchronized(lock) {
            running = false
            queue.clear()
            queuedBytes = 0L
            lock.notifyAll()
            output = track
            thread = writerThread
        }
        try { output?.pause() } catch (_: Exception) { }
        try { output?.flush() } catch (_: Exception) { }
        thread?.interrupt()
        try { thread?.join(500L) } catch (_: InterruptedException) { }
        if (thread?.isAlive == true) {
            // Releasing a stuck AudioTrack unblocks WRITE_BLOCKING without
            // leaving a writer thread attached to a destroyed player.
            try { output?.release() } catch (_: Exception) { }
            thread?.interrupt()
            try { thread?.join(250L) } catch (_: InterruptedException) { }
        } else {
            try { output?.stop() } catch (_: Exception) { }
            try { output?.release() } catch (_: Exception) { }
        }
        synchronized(lock) {
            track = null
            writerThread = null
            inFlightBytes = 0L
            writtenFrames = 0L
        }
        unregisterRouteCallback()
        return snapshot
    }
}
