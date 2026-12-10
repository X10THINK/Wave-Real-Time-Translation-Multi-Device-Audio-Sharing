package com.x10think.wave

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioPlaybackCaptureConfiguration
import android.media.AudioRecord
import android.media.AudioTrack
import android.media.MediaRecorder
import android.media.audiofx.AcousticEchoCanceler
import android.media.audiofx.AutomaticGainControl
import android.media.audiofx.NoiseSuppressor
import android.media.projection.MediaProjection
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.os.SystemClock
import java.util.TreeMap
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.locks.LockSupport
import kotlin.math.max

/** Real-time audio never crosses the Flutter event channel. V2 has a common host-clock playout deadline. */
internal class AudioPipeline(
    private val context: Context,
    private val maxQueuedFrames: Int = 20,
    private val onFrame: (ByteArray, Long) -> Unit,
) {
    companion object {
        private const val RATE = 16_000
        private const val FRAME_NS = 20_000_000L
        private const val WRITE_AHEAD_NS = 10_000_000L // heuristic; Android output hardware is not sample-locked
    }

    init { require(maxQueuedFrames in 8..80) }
    private data class Scheduled(val pcm: ByteArray, val deadlineNs: Long)
    private val captureRunning = AtomicBoolean(false)
    private val playbackRunning = AtomicBoolean(false)
    private val playbackEpoch=java.util.concurrent.atomic.AtomicInteger(0)
    private val reorderLock = Any()
    private val frames = TreeMap<Int, Scheduled>()
    val droppedPlayback = AtomicLong()
    val latePlayback = AtomicLong()
    val underruns = AtomicLong()
    val decodedFrames = AtomicLong()
    @Volatile private var lastReceivedAudioMs = 0L
    @Volatile private var playbackStartedAtMs = 0L
    @Volatile private var firstAudioReceived = false
    @Volatile private var firstAudioRecoveryAtMs = 0L
    @Volatile private var firstAudioRecoveryAttempts = 0
    private var recoveredReceiveAtMs = 0L

    /** Attempt one timeline re-prime per audible stream stall. Silence before
     * a first frame, remote pause and intentional local mute do not recover. */
    fun recoverNetworkStall(now: Long): Boolean {
        val received = lastReceivedAudioMs
        if (!playbackEnabled || !sessionPlaybackEnabled || !hostPlaybackEnabled ||
            received == 0L || received == recoveredReceiveAtMs ||
            now - received < 2500L) return false
        recoveredReceiveAtMs = received
        resetPlaybackStream()
        return true
    }

    /** A joined receiver can be connected/heartbeating yet never receive its first frame. */
    fun recoverFirstAudioTimeout(now: Long, timeoutMs: Long = 4_500L): Boolean {
        if (!playbackRunning.get() || !playbackEnabled || !sessionPlaybackEnabled ||
            !hostPlaybackEnabled || firstAudioReceived || firstAudioRecoveryAttempts >= 3) return false
        val started = playbackStartedAtMs
        if (started <= 0L || now - started < timeoutMs ||
            now - firstAudioRecoveryAtMs < timeoutMs) return false
        firstAudioRecoveryAtMs = now
        firstAudioRecoveryAttempts++
        resetPlaybackStream(resetFirstAudioAttempts = false)
        return true
    }

    fun firstAudioRecoveryCount(): Int = firstAudioRecoveryAttempts
    fun hasReceivedFirstAudio(): Boolean = firstAudioReceived

    fun receivedAudioAgeMs(now: Long): Long? =
        lastReceivedAudioMs.takeIf { it > 0L }?.let { now - it }

    @Volatile var outputErrorMs: Double? = null
        private set
    @Volatile var outputRoute: Int? = null
        private set
    @Volatile var jitterMs = 0.0
        private set
    private var previousDeadline = 0L
    private var previousArrival = 0L
    private var highSequence = -1
    val sequenceGaps = AtomicLong()
    val queueDepth: Int get() = synchronized(reorderLock) { frames.size }
    val writeErrors = AtomicLong()
    val partialWrites = AtomicLong()
    val audioTrackUnderruns = AtomicLong()
    @Volatile var lastWriteError: Int = 0
        private set
    val isPlaybackRunning: Boolean get() = playbackRunning.get()
    @Volatile var primeFrames = 2
    @Volatile var sourceKind = "off"
        private set
    /** Local and Host requested gains are independent; neither changes system volume. */
    var volume = 0.65f
        @Synchronized set(value) { field = value.coerceIn(0f, 1f); updateOutputGain() }
    @Volatile var playbackEnabled = true
        @Synchronized set(value) {
            val wasEnabled = field
            field = value
            if (!wasEnabled && value) resetPlaybackStream() // resume at latest live Host timeline
            updateOutputGain()
        }
    /** Global Host play/pause is independent of receiver-local and Host-per-peer controls. */
    @Volatile var sessionPlaybackEnabled = true
        @Synchronized set(value) {
            val was=field
            field=value
            if(!was && value)resetPlaybackStream()
            updateOutputGain()
        }
    var hostVolume = 1.0f
        @Synchronized set(value) {field=value.coerceIn(0f,1f);updateOutputGain()}
    @Volatile var hostPlaybackEnabled = true
        @Synchronized set(value) {
            val wasEnabled=field
            field=value
            if(!wasEnabled && value) resetPlaybackStream()
            updateOutputGain()
        }
    @Synchronized private fun updateOutputGain() {
        val gain = if (playbackEnabled && hostPlaybackEnabled && sessionPlaybackEnabled) volume * hostVolume else 0f
        try { track?.setVolume(gain) } catch (_: Exception) { }
    }
    @Volatile private var record: AudioRecord? = null
    @Volatile private var track: AudioTrack? = null
    private val lastTrackUnderruns = java.util.concurrent.atomic.AtomicInteger(0)

    /** Audio Share deliberately uses the original Android AudioTrack engine. */
    val outputEngineName: String get() = "AudioTrack"
    val audioTrackSampleRateHz: Int get() = try { track?.sampleRate ?: RATE } catch (_: Exception) { RATE }
    val audioTrackBufferFrames: Int get() = try { track?.bufferSizeInFrames ?: 0 } catch (_: Exception) { 0 }
    val audioTrackCapacityFrames: Int get() = try { track?.bufferCapacityInFrames ?: 0 } catch (_: Exception) { 0 }
    val audioTrackBufferMs: Int get() = if (audioTrackSampleRateHz > 0)
        (audioTrackBufferFrames * 1000L / audioTrackSampleRateHz).toInt() else 0

    /** Start a clean session without replacing the legacy playback engine. */
    fun beginSession() {
        registerRouteCallback()
        firstAudioRecoveryAttempts = 0
        firstAudioRecoveryAtMs = 0L
        resetPlaybackDiagnostics()
        resetPlaybackStream()
    }
    private var captureThread: Thread? = null
    private var playbackThread: Thread? = null
    private var aec: AcousticEchoCanceler? = null
    private var ns: NoiseSuppressor? = null
    private var agc: AutomaticGainControl? = null
    private var projection: MediaProjection? = null
    private var projectionCallback: MediaProjection.Callback? = null
    private val manager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val routeHandler = Handler(Looper.getMainLooper())
    @Volatile private var routeCallbackRegistered = false
    @Volatile private var outputRouteFingerprint = ""
    @Volatile private var inputRouteFingerprint = ""
    @Volatile private var lastRouteRecoveryAtMs = 0L
    val routeChangeCount = AtomicLong(0L)
    private val routeCallback = object : AudioDeviceCallback() {
        override fun onAudioDevicesAdded(addedDevices: Array<out AudioDeviceInfo>) = scheduleRouteCheck()
        override fun onAudioDevicesRemoved(removedDevices: Array<out AudioDeviceInfo>) = scheduleRouteCheck()
    }
    private var previousMode: Int? = null

    private fun currentOutputRouteFingerprint(): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return "legacy"
        val available = try {
            manager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
                .sortedBy { it.id }.joinToString(",") { "${it.id}:${it.type}" }
        } catch (_: Exception) { "unknown" }
        val routed = try { track?.routedDevice?.let { "${it.id}:${it.type}" } ?: "none" }
            catch (_: Exception) { "unknown" }
        return "$routed|$available"
    }

    private fun currentInputRouteFingerprint(): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return "legacy"
        val available = try {
            manager.getDevices(AudioManager.GET_DEVICES_INPUTS)
                .sortedBy { it.id }.joinToString(",") { "${it.id}:${it.type}" }
        } catch (_: Exception) { "unknown" }
        val routed = try { record?.routedDevice?.let { "${it.id}:${it.type}" } ?: "none" }
            catch (_: Exception) { "unknown" }
        return "$routed|$available"
    }

    @Synchronized private fun registerRouteCallback() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M || routeCallbackRegistered) return
        try {
            manager.registerAudioDeviceCallback(routeCallback, routeHandler)
            outputRouteFingerprint = currentOutputRouteFingerprint()
            inputRouteFingerprint = currentInputRouteFingerprint()
            routeCallbackRegistered = true
        } catch (_: Exception) { }
    }

    @Synchronized private fun unregisterRouteCallback() {
        if (!routeCallbackRegistered) return
        try { manager.unregisterAudioDeviceCallback(routeCallback) } catch (_: Exception) { }
        routeCallbackRegistered = false
    }

    private fun scheduleRouteCheck() {
        routeHandler.postDelayed({
            val nextOutput = currentOutputRouteFingerprint()
            val nextInput = currentInputRouteFingerprint()
            val outputChanged = nextOutput != outputRouteFingerprint
            val inputChanged = nextInput != inputRouteFingerprint
            if (!outputChanged && !inputChanged) return@postDelayed
            outputRouteFingerprint = nextOutput
            inputRouteFingerprint = nextInput
            routeChangeCount.incrementAndGet()
            val now = SystemClock.elapsedRealtime()
            if (outputChanged && playbackRunning.get() && now - lastRouteRecoveryAtMs >= 900L) {
                lastRouteRecoveryAtMs = now
                // Recreate only this device's output AudioTrack. Never restart
                // the transport, room or another receiver.
                Thread({
                    try { recoverPlayback() } catch (_: Exception) { }
                }, "WaveLocalAudioOutputRouteRecovery").apply { isDaemon = true; start() }
            }
            if (inputChanged && captureRunning.get() && sourceKind == "microphone") {
                // Reopen only this device's AudioRecord so Android can select
                // the newly active headset microphone or built-in input.
                Thread({
                    try {
                        synchronized(this@AudioPipeline) {
                            if (captureRunning.get() && sourceKind == "microphone") startCapture()
                        }
                    } catch (_: Exception) { }
                }, "WaveLocalAudioInputRouteRecovery").apply { isDaemon = true; start() }
            }
        }, 250L)
    }

    val isCapturing: Boolean get() = captureRunning.get()
    val pendingFrames: Int get() = synchronized(reorderLock) { frames.size }
    val queueCapacityFrames: Int get() = maxQueuedFrames
    private fun pcmFormat(mask: Int) = AudioFormat.Builder()
        .setEncoding(AudioFormat.ENCODING_PCM_16BIT).setSampleRate(RATE).setChannelMask(mask).build()

    @SuppressLint("MissingPermission")
    @Synchronized fun startCapture() {
        if (captureRunning.get() && sourceKind == "microphone") return
        stopCapture()
        requireAudioPermission()
        val min = AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
        check(min > 0) { "AudioRecord not supported" }
        // VOICE_COMMUNICATION source enables compatible platform speech processing.
        // Do NOT force global MODE_IN_COMMUNICATION: on many phones this reroutes
        // local media/speaker output and makes microphone audio appear muffled.
        previousMode = null
        val r = try {
            AudioRecord.Builder()
                .setAudioSource(MediaRecorder.AudioSource.VOICE_COMMUNICATION)
                .setAudioFormat(pcmFormat(AudioFormat.CHANNEL_IN_MONO))
                .setBufferSizeInBytes(max(min, MeshProtocol.FRAME_BYTES * 4)).build()
        } catch (t: Throwable) {
            previousMode?.let { manager.mode = it }; previousMode = null
            throw t
        }
        if (r.state != AudioRecord.STATE_INITIALIZED) { r.release(); error("Microphone unavailable") }
        try { if (AcousticEchoCanceler.isAvailable()) aec = AcousticEchoCanceler.create(r.audioSessionId)?.apply { enabled = true } } catch (_: Exception) {}
        try { if (NoiseSuppressor.isAvailable()) ns = NoiseSuppressor.create(r.audioSessionId)?.apply { enabled = true } } catch (_: Exception) {}
        // Avoid forcing a second AGC stage. Several OEM audio paths already
        // apply gain control to VOICE_COMMUNICATION; double AGC causes pumping.
        // Keep AGC off by default; investigate device-specific processing later.
        startRecording(r, "microphone")
    }

    /** MediaProjection permission MUST be granted by visible user action for each new session. */
    @SuppressLint("MissingPermission")
    @Synchronized fun startDeviceAudio(proj: MediaProjection) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            error("Device playback capture requires Android 10+")
        }
        requireAudioPermission()
        stopCapture()
        val config = AudioPlaybackCaptureConfiguration.Builder(proj)
            .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
            .addMatchingUsage(AudioAttributes.USAGE_GAME)
            .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN).build()
        val min = AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
        check(min > 0) { "Playback capture PCM format unavailable" }
        val cb = object : MediaProjection.Callback() {
            override fun onStop() { Thread { stopCapture() }.start() }
        }
        proj.registerCallback(cb, Handler(Looper.getMainLooper()))
        try {
            val r = AudioRecord.Builder().setAudioPlaybackCaptureConfig(config)
                .setAudioFormat(pcmFormat(AudioFormat.CHANNEL_IN_MONO))
                .setBufferSizeInBytes(max(min, MeshProtocol.FRAME_BYTES * 4)).build()
            if (r.state != AudioRecord.STATE_INITIALIZED) { r.release(); error("Playback capture unavailable") }
            projection = proj; projectionCallback = cb
            startRecording(r, "deviceAudio")
        } catch (t: Throwable) {
            try { proj.unregisterCallback(cb) } catch (_: Exception) {}
            try { proj.stop() } catch (_: Exception) {}
            throw t
        }
    }

    private fun requireAudioPermission() {
        check(context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
            "Microphone / audio capture permission required"
        }
    }

    private fun startRecording(r: AudioRecord, kind: String) {
        record = r
        try { r.startRecording() } catch (t: Throwable) { cleanupCapture(); throw t }
        sourceKind = kind
        captureRunning.set(true)
        captureThread = Thread({
            Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO)
            val stamp = android.media.AudioTimestamp()
            var readSamples = 0L
            var consecutiveReadErrors=0
            while (captureRunning.get()) {
                val pcm = ByteArray(MeshProtocol.FRAME_BYTES)
                var filled = 0
                while (filled < pcm.size && captureRunning.get()) {
                    val count = r.read(pcm, filled, pcm.size - filled, AudioRecord.READ_BLOCKING)
                    if (count <= 0) { filled = -1; break }
                    filled += count
                }
                if(filled < 0) {
                    consecutiveReadErrors++
                    if(consecutiveReadErrors>=5) {
                        // Do not busy-spin forever while reporting a live microphone.
                        captureRunning.set(false);sourceKind="off"
                        break
                    }
                    try {Thread.sleep(20)}catch (_:InterruptedException){break}
                    continue
                }
                consecutiveReadErrors=0
                if (filled == pcm.size && captureRunning.get()) {
                    val now = SystemClock.elapsedRealtimeNanos()
                    val valid = r.getTimestamp(stamp, android.media.AudioTimestamp.TIMEBASE_BOOTTIME) == AudioRecord.SUCCESS
                    val firstSample = stamp.nanoTime + (readSamples - stamp.framePosition) * 1_000_000_000L / RATE
                    val captured = if (valid && firstSample in (now - 500_000_000L)..now) firstSample else now - FRAME_NS
                    readSamples += filled / 2
                    onFrame(pcm, captured)
                }
            }
            // Handle device/permission loss without leaving a dead microphone
            // object marked "active". Do not release a newer replacement record.
            synchronized(this@AudioPipeline) {
                if(record === r && !captureRunning.get()) cleanupCapture()
            }
        }, "MeshCapture-$kind").apply { start() }
    }

    @Synchronized fun stopCapture() {
        captureRunning.set(false)
        try { record?.stop() } catch (_: Exception) {}
        try { captureThread?.join(350) } catch (_: InterruptedException) {}
        cleanupCapture()
    }

    private fun cleanupCapture() {
        try { aec?.release() } catch (_: Exception) {}; aec = null
        try { ns?.release() } catch (_: Exception) {}; ns = null
        try { agc?.release() } catch (_: Exception) {}; agc = null
        try { record?.release() } catch (_: Exception) {}; record = null
        previousMode?.let { try { manager.mode = it } catch (_: Exception) {} }; previousMode = null
        val old = projection; val cb = projectionCallback
        projection = null; projectionCallback = null
        if (old != null && cb != null) try { old.unregisterCallback(cb) } catch (_: Exception) {}
        try { old?.stop() } catch (_: Exception) {}
        sourceKind = "off"; captureThread = null
    }

    fun resetPlaybackDiagnostics() {
        writeErrors.set(0L)
        partialWrites.set(0L)
        lastWriteError = 0
        audioTrackUnderruns.set(0L)
        lastTrackUnderruns.set(0)
    }

    @Synchronized fun startPlayback() {
        if (playbackRunning.get()) return
        registerRouteCallback()

        // Preserve the legacy AudioTrack playback path. Request a 40 ms media
        // buffer; Android's device-specific minimum still wins when larger.
        // Scheduled 20 ms writes keep the software queue independently bounded.
        val t = Pcm16AudioTrackIO.createLowLatencyMonoTrack(
            sampleRateHz = RATE,
            usage = AudioAttributes.USAGE_MEDIA,
            bufferDurationMs = 40,
            contentType = AudioAttributes.CONTENT_TYPE_MUSIC,
        )
        if (t.state != AudioTrack.STATE_INITIALIZED) {
            t.release()
            error("Could not start receiver speaker")
        }
        track = t
        t.setVolume(if (playbackEnabled && hostPlaybackEnabled && sessionPlaybackEnabled) volume * hostVolume else 0f)
        synchronized(reorderLock) { frames.clear() }
        playbackStartedAtMs = SystemClock.elapsedRealtime()
        firstAudioReceived = false
        playbackRunning.set(true)
        playbackThread = Thread({
            Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO)
            val silence = ByteArray(MeshProtocol.FRAME_BYTES)
            var nextSeq: Int? = null
            var nextDeadlineNs = 0L
            var consecutiveMisses = 0
            var writtenSamples = 0L
            val presentation = android.media.AudioTimestamp()
            var started = false
            var knownEpoch=playbackEpoch.get()
            while (playbackRunning.get()) {
                if(knownEpoch!=playbackEpoch.get()) {
                    knownEpoch=playbackEpoch.get()
                    nextSeq=null;nextDeadlineNs=0;consecutiveMisses=0
                    try { t.pause(); t.flush() } catch (_: Exception) {}
                    writtenSamples = 0; outputErrorMs = null
                    started=false
                }
                if (!playbackEnabled || !hostPlaybackEnabled || !sessionPlaybackEnabled) {
                    synchronized(reorderLock) { frames.clear() }
                    nextSeq=null;nextDeadlineNs=0;consecutiveMisses=0
                    if (started) {
                        try { t.pause(); t.flush() } catch (_: Exception) {}
                        writtenSamples = 0; outputErrorMs = null
                    started=false
                    }
                    LockSupport.parkNanos(10_000_000L)
                    if (Thread.currentThread().isInterrupted && !playbackRunning.get()) break
                    continue
                }
                var shouldWaitForPrime = false
                synchronized(reorderLock) {
                    if (nextSeq == null) {
                        // Never start from an already-expired first frame.
                        val now = SystemClock.elapsedRealtimeNanos()
                        while (frames.isNotEmpty() && frames.firstEntry().value.deadlineNs < now + WRITE_AHEAD_NS) {
                            frames.pollFirstEntry()
                            latePlayback.incrementAndGet()
                        }
                        if (frames.size < primeFrames) shouldWaitForPrime = true
                        else {
                            val entry = frames.firstEntry()
                            nextSeq = entry.key
                            nextDeadlineNs = entry.value.deadlineNs
                            consecutiveMisses = 0
                        }
                    }
                }
                if (shouldWaitForPrime) {
                    LockSupport.parkNanos(4_000_000L)
                    if (!playbackRunning.get()) break
                    continue
                }
                val seq = nextSeq ?: continue
                val now = SystemClock.elapsedRealtimeNanos()
                if (nextDeadlineNs < now - 90_000_000L) {
                    // A lagging device must skip rather than progressively increase audio latency.
                    droppedPlayback.incrementAndGet()
                    nextSeq = null
                    continue
                }
                val waitNs = nextDeadlineNs - WRITE_AHEAD_NS - now
                if (waitNs > 0) {
                    LockSupport.parkNanos(waitNs)
                    if (!playbackRunning.get()) break
                }
                if (knownEpoch != playbackEpoch.get()) continue
                // IMPORTANT: only dequeue at scheduled write time; a late-arriving packet may
                // still be in time for its playout deadline.
                val frame = synchronized(reorderLock) {
                    frames.headMap(seq, false).clear()
                    frames.remove(seq)
                }
                if (frame == null) { consecutiveMisses++; underruns.incrementAndGet() }
                else {
                    consecutiveMisses = 0
                    val divergence = frame.deadlineNs - nextDeadlineNs
                    nextDeadlineNs += (divergence / 8).coerceIn(-2_000_000L, 4_000_000L)
                }
                if (consecutiveMisses >= 6) { nextSeq = null; continue }
                if (knownEpoch != playbackEpoch.get()) continue
                val outputPcm = frame?.pcm ?: silence
                try {
                    if (!started) { t.play(); started = true }
                    if (!writeFrameFully(t, outputPcm)) {
                        // Mark the thread stopped so the session watchdog can
                        // recreate a dead AudioTrack instead of seeing a false
                        // "running" state forever.
                        if (playbackRunning.get()) {
                            writeErrors.incrementAndGet()
                            if (lastWriteError == 0) lastWriteError = AudioTrack.ERROR_INVALID_OPERATION
                            playbackRunning.set(false)
                        }
                        break
                    }
                    if (seq % 10 == 0 && t.getTimestamp(presentation)) {
                        val pendingSamples = writtenSamples - presentation.framePosition
                        if (pendingSamples in -RATE.toLong()..RATE.toLong()) {
                            val estimatedNs = presentation.nanoTime +
                                (SystemClock.elapsedRealtimeNanos() - System.nanoTime()) +
                                pendingSamples * 1_000_000_000L / RATE
                            outputErrorMs = (estimatedNs - nextDeadlineNs) / 1e6
                        }
                        outputRoute = t.routedDevice?.type
                    }
                    writtenSamples += outputPcm.size / 2
                    sampleTrackUnderruns(t)
                } catch (_: Exception) {
                    writeErrors.incrementAndGet()
                    lastWriteError = AudioTrack.ERROR_INVALID_OPERATION
                    playbackRunning.set(false)
                    break
                }
                nextSeq = seq + 1
                nextDeadlineNs += FRAME_NS
            }
            // If the output failed, the session watchdog owns AudioTrack recovery.
        }, "MeshScheduledSpeaker").apply { start() }
    }

    /**
     * AudioTrack blocking writes are expected to complete, but a short write or
     * error must not be treated as a complete 20 ms frame. Retry short positive
     * writes and fail closed on repeated zero/negative results.
     */
    private fun writeFrameFully(output: AudioTrack, pcm: ByteArray): Boolean {
        var offset = 0
        val expires = SystemClock.elapsedRealtimeNanos() + FRAME_NS * 2
        while (offset < pcm.size && playbackRunning.get()) {
            if (SystemClock.elapsedRealtimeNanos() >= expires) { lastWriteError = AudioTrack.ERROR_INVALID_OPERATION; return false }
            val remaining = pcm.size - offset
            val written = output.write(pcm, offset, remaining, AudioTrack.WRITE_NON_BLOCKING)
            when {
                written > 0 -> {
                    if (written < remaining) partialWrites.incrementAndGet()
                    offset += written
                }
                written == 0 -> {
                    LockSupport.parkNanos(500_000L)
                }
                else -> {
                    lastWriteError = written
                    return false
                }
            }
        }
        return offset == pcm.size
    }

    /** Reset sequence/jitter state when the elected Host changes or media seeks.
     * Otherwise new stream seq=0 can be ignored behind old sequence values. */
    private fun sampleTrackUnderruns(output: AudioTrack) {
        val current = try { output.underrunCount } catch (_: Exception) { return }
        val previous = lastTrackUnderruns.getAndSet(current)
        if (current > previous) audioTrackUnderruns.addAndGet((current - previous).toLong())
    }

    fun resetPlaybackStream(resetFirstAudioAttempts: Boolean = true) {
        synchronized(reorderLock) {
            frames.clear()
            previousDeadline = 0
            highSequence = -1
            jitterMs = 0.0
        }
        playbackStartedAtMs = SystemClock.elapsedRealtime()
        firstAudioReceived = false
        if (resetFirstAudioAttempts) firstAudioRecoveryAttempts = 0
        lastReceivedAudioMs = 0L
        playbackEpoch.incrementAndGet()
    }

    /** Invoked for unique audio packets only, with host-clock offset established by four-way sync. */
    fun enqueue(sequence: Int, pcm: ByteArray, deadlineNs: Long) {
        if (!playbackRunning.get()) return
        if (pcm.size != MeshProtocol.FRAME_BYTES) { droppedPlayback.incrementAndGet(); return }
        decodedFrames.incrementAndGet()
        lastReceivedAudioMs = SystemClock.elapsedRealtime()
        firstAudioReceived = true
        firstAudioRecoveryAttempts = 0
        val now = SystemClock.elapsedRealtimeNanos()
        if (deadlineNs < now - 15_000_000L) { latePlayback.incrementAndGet(); return }
        if (deadlineNs > now + 720_000_000L) { droppedPlayback.incrementAndGet(); return }
        synchronized(reorderLock) {
            if (sequence > highSequence) {
                if (highSequence >= 0 && previousDeadline != 0L) {
                    sequenceGaps.addAndGet((sequence - highSequence - 1).toLong())
                    val variation = kotlin.math.abs((now - previousArrival) - (deadlineNs - previousDeadline)) / 1e6
                    jitterMs += (variation - jitterMs) / 16
                }
                highSequence = sequence
                previousDeadline = deadlineNs
                previousArrival = now
            }
            // First packet wins. Never overwrite a queued frame with a later duplicate.
            if (!frames.containsKey(sequence)) frames[sequence] = Scheduled(pcm, deadlineNs)
            val capacity = maxOf(maxQueuedFrames, ((deadlineNs - now).coerceAtLeast(0) / FRAME_NS).toInt() + 4).coerceAtMost(40)
            while (frames.size > capacity) { frames.pollFirstEntry(); droppedPlayback.incrementAndGet() }
        }
    }

    /** Recreate a failed receiver AudioTrack without resetting the Host session. */
    @Synchronized fun recoverPlayback() {
        if (!playbackEnabled || !sessionPlaybackEnabled || !hostPlaybackEnabled) return
        if (playbackRunning.get()) stopPlayback()
        resetPlaybackStream()
        startPlayback()
    }

    @Synchronized fun stopPlayback() {
        playbackRunning.set(false)
        playbackThread?.interrupt()
        try { track?.pause() } catch (_: Exception) {}
        try { track?.flush() } catch (_: Exception) {}
        try { playbackThread?.join(350) } catch (_: InterruptedException) {}
        try { track?.release() } catch (_: Exception) {}
        track = null
        playbackThread = null
        synchronized(reorderLock) { frames.clear() }
    }

    /** Local WAVE Media3 audio is already decoded in process: no MediaProjection or
     * RECORD_AUDIO runtime permission is required for this source. */
    @Synchronized fun useInternalMedia() {
        stopCapture()
        sourceKind = "internalMedia"
    }
    fun acceptInternalMedia(pcm: ByteArray, capturedNs: Long) {
        if (sourceKind == "internalMedia" && pcm.size == MeshProtocol.FRAME_BYTES) {
            onFrame(pcm, capturedNs)
        }
    }
    @Synchronized fun releaseInternalMedia() {
        if (sourceKind == "internalMedia") sourceKind = "off"
    }
    fun stopAll() {
        stopCapture()
        releaseInternalMedia()
        stopPlayback()
        unregisterRouteCallback()
    }
}
