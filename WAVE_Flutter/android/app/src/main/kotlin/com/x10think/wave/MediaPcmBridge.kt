package com.x10think.wave

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicLong
import kotlin.math.roundToInt

/** Converts Media3's interleaved PCM16 (usually 44.1/48 kHz stereo) into the
 * 20 ms / 16 kHz / mono frames required by the current WAVE transport.
 * This is a continuous resampler: fractional phase is NOT reset at buffer edges.
 * No Android dependency; exercised by desktop JVM tests.
 *
 * A windowed-sinc low-pass filter suppresses aliases before decimation.
 */
internal class MediaPcmBridge(
    private val timedOutput: ((ByteArray, Long) -> Unit)? = null,
    private val output: (ByteArray) -> Unit,
) {
    private var inputHz = 0
    private var channels = 0
    private var inputIndex = 0L
    private var nextOutputIndex = 0.0
    private var taps = DoubleArray(0)
    private var samples = DoubleArray(0)
    private var cursor = 0
    private var previous = 0.0
    private var partial = ByteArray(MeshProtocol.FRAME_BYTES)
    private var written = 0
    private var partialFrameCapturedNs = 0L
    val completedFrames = AtomicLong(0)
    var rejectedFormats = AtomicLong(0)
        private set

    @Synchronized fun configure(rate: Int, channelCount: Int, encoding: Int) {
        // Android/Media3 ENCODING_PCM_16BIT has value 2.
        if (rate !in 8_000..192_000 || channelCount !in 1..8 || encoding != 2) {
            inputHz = 0; channels = 0; rejectedFormats.incrementAndGet(); return
        }
        taps = if (rate <= 16_000) DoubleArray(0) else {
            val half = (rate / 1400).coerceIn(16,140)
            val cutoff = 7300.0 / rate
            val kernel = DoubleArray(2*half+1) { i ->
                val t = i-half
                val sinc = if(t==0) 2*cutoff else kotlin.math.sin(2*Math.PI*cutoff*t)/(Math.PI*t)
                sinc * (0.5 - 0.5*kotlin.math.cos(Math.PI*i/half))
            }
            val gain = kernel.sum()
            DoubleArray(kernel.size) { kernel[it]/gain }
        }
        samples = DoubleArray(taps.size)
        cursor = 0
        inputHz = rate; channels = channelCount
        inputIndex = 0L; nextOutputIndex = 0.0; previous = 0.0
        written = 0; partialFrameCapturedNs = 0L
        partial = ByteArray(MeshProtocol.FRAME_BYTES)
    }

    @Synchronized fun accept(source: ByteBuffer, capturedAtNs: Long? = null) {
        if (inputHz == 0 || channels == 0) return
        val bytes = source.asReadOnlyBuffer().order(ByteOrder.LITTLE_ENDIAN)
        val stride = channels * 2
        val frames = bytes.remaining() / stride
        if (frames == 0) return
        val step = inputHz.toDouble() / 16_000.0
        var outputSamplesInThisBuffer = 0L
        for (i in 0 until frames) {
            var sum = 0.0
            for (ch in 0 until channels) sum += bytes.short.toDouble()
            var sample = sum / channels
            if(taps.isNotEmpty()) {
                samples[cursor] = sample
                var read = cursor
                sample = 0.0
                for(coefficient in taps) {
                    sample += samples[read] * coefficient
                    if (--read < 0) read = samples.lastIndex
                }
                cursor = (cursor + 1) % samples.size
            }
            val index = inputIndex.toDouble()
            while (nextOutputIndex <= index + 0.000000001) {
                val fraction = if (inputIndex == 0L) 1.0
                               else (nextOutputIndex - (inputIndex - 1).toDouble()).coerceIn(0.0, 1.0)
                val interpolated = (previous + (sample - previous) * fraction)
                    .roundToInt().coerceIn(-32768, 32767)
                if (written == 0 && capturedAtNs != null) {
                    partialFrameCapturedNs = capturedAtNs +
                        (outputSamplesInThisBuffer * 1_000_000_000L / 16_000L)
                }
                partial[written++] = (interpolated and 255).toByte()
                partial[written++] = ((interpolated shr 8) and 255).toByte()
                if (written == MeshProtocol.FRAME_BYTES) {
                    val complete = partial
                    partial = ByteArray(MeshProtocol.FRAME_BYTES)
                    written = 0
                    completedFrames.incrementAndGet()
                    // Legacy one-argument callback remains for JVM signal tests.
                    output(complete)
                    if (partialFrameCapturedNs != 0L) {
                        timedOutput?.invoke(complete, partialFrameCapturedNs)
                    }
                    partialFrameCapturedNs = 0L
                }
                outputSamplesInThisBuffer++
                nextOutputIndex += step
            }
            previous = sample
            inputIndex++
        }
    }
    @Synchronized fun reset() {
        samples.fill(0.0); cursor=0; written=0; partialFrameCapturedNs=0L
        inputIndex=0; nextOutputIndex=0.0; previous=0.0
    }
}

/** One active WAVE session at a time. Media3's render callback only copies and
 * offers the decoded PCM into a tiny bounded queue. Resampling, mono conversion
 * and 20 ms framing run on a dedicated worker, never on Media3's audio callback.
 * If the worker falls behind, the oldest queued source block is discarded so
 * the stream returns to live audio instead of accumulating stale playback.
 */
internal object WaveInternalMediaTap {
    private data class QueuedMediaBuffer(
        val bytes: ByteArray,
        val generation: Long,
        val capturedAtNs: Long,
        val enqueuedAtNs: Long,
    )
    @Volatile private var sink: ((ByteArray, Long)->Unit)? = null
    private val bridge = MediaPcmBridge(
        timedOutput = { frame, capturedNs -> sink?.invoke(frame, capturedNs) },
        output = {},
    )
    private val inputQueue = java.util.concurrent.ArrayBlockingQueue<QueuedMediaBuffer>(8)
    private val generation = AtomicLong(0)
    private val droppedBuffers = AtomicLong(0)
    private val staleBuffers = AtomicLong(0)
    private val processedBuffers = AtomicLong(0)
    private val peakQueueDepth = AtomicLong(0)
    private val maxQueueAgeMs = AtomicLong(0)
    private val workerStarted = java.util.concurrent.atomic.AtomicBoolean(false)

    private fun ensureWorker() {
        if (!workerStarted.compareAndSet(false, true)) return
        Thread({
            while (!Thread.currentThread().isInterrupted) {
                val item = try { inputQueue.take() }
                    catch (_: InterruptedException) { break }
                val ageMs = ((System.nanoTime() - item.enqueuedAtNs).coerceAtLeast(0L) / 1_000_000L)
                maxQueueAgeMs.updateAndGet { previous -> maxOf(previous, ageMs) }
                if (ageMs > 180L) {
                    staleBuffers.incrementAndGet()
                    synchronized(bridge) { bridge.reset() }
                    continue // Return to live media; never play a long stale backlog.
                }
                synchronized(bridge) {
                    if (item.generation == generation.get() && sink != null) {
                        bridge.accept(ByteBuffer.wrap(item.bytes).order(ByteOrder.LITTLE_ENDIAN), item.capturedAtNs)
                        processedBuffers.incrementAndGet()
                    }
                }
            }
            workerStarted.set(false)
        }, "WaveMediaPcmWorker").apply {
            isDaemon = true
            start()
        }
    }

    fun hasSink(callback: (ByteArray, Long) -> Unit): Boolean = sink === callback

    fun setSink(callback: ((ByteArray, Long)->Unit)?) = synchronized(bridge) {
        generation.incrementAndGet()
        inputQueue.clear()
        sink = callback
        bridge.reset()
        if (callback != null) {
            bridge.completedFrames.set(0)
            ensureWorker()
        }
    }

    fun detachSink(callback: (ByteArray, Long)->Unit) = synchronized(bridge) {
        if (sink === callback) {
            generation.incrementAndGet()
            sink = null
            inputQueue.clear()
            bridge.reset()
        }
    }

    fun attached(): Boolean = sink != null
    private var formatRate = 0
    private var formatChannels = 0
    private var formatEncoding = 0
    private var playbackSpeed = 1f
    fun setSpeed(speed: Float) = synchronized(bridge) {
        playbackSpeed = speed.coerceIn(0.5f, 2f)
        if (formatRate > 0) setInputFormat(formatRate, formatChannels, formatEncoding)
    }
    fun setInputFormat(rate: Int, channelCount: Int, encoding: Int) = synchronized(bridge) {
        generation.incrementAndGet()
        inputQueue.clear()
        formatRate = rate
        formatChannels = channelCount
        formatEncoding = encoding
        bridge.configure((rate * playbackSpeed).roundToInt(), channelCount, encoding)
    }

    /** Called from Media3's audio callback: bounded copy + offer only. */
    fun takeBuffer(buffer: ByteBuffer, capturedAtNs: Long) {
        if (sink == null) return
        val capturedGeneration = generation.get()
        val view = buffer.asReadOnlyBuffer()
        if (!view.hasRemaining()) return
        val bytes = ByteArray(view.remaining())
        view.get(bytes)
        // Do not let a buffer copied before a source/session switch enter the
        // new owner's queue after the switch has completed.
        if (sink == null || generation.get() != capturedGeneration) return
        val item = QueuedMediaBuffer(bytes, capturedGeneration, capturedAtNs, System.nanoTime())
        if (!inputQueue.offer(item)) {
            inputQueue.poll()
            droppedBuffers.incrementAndGet()
            if (!inputQueue.offer(item)) droppedBuffers.incrementAndGet()
        }
        peakQueueDepth.updateAndGet { previous -> maxOf(previous, inputQueue.size.toLong()) }
    }

    fun frameCount(): Long = bridge.completedFrames.get()
    fun pendingBufferCount(): Int = inputQueue.size
    fun droppedInputBuffers(): Long = droppedBuffers.get()
    fun staleInputBuffers(): Long = staleBuffers.get()
    fun processedInputBuffers(): Long = processedBuffers.get()
    fun peakInputQueueDepth(): Long = peakQueueDepth.get()
    fun maxInputQueueAgeMs(): Long = maxQueueAgeMs.get()

    fun reset() = synchronized(bridge) {
        generation.incrementAndGet()
        inputQueue.clear()
        bridge.reset()
    }
}
