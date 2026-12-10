package com.x10think.wave

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import kotlin.math.max

/** Shared low-latency PCM16 mono AudioTrack construction and complete-write helper.
 * Audio Share uses 16 kHz/media output; translated Calls use 24 kHz/voice output.
 * Each feature still owns its own queue, clock, lifecycle and AudioTrack instance.
 */
internal object Pcm16AudioTrackIO {
    fun createLowLatencyMonoTrack(
        sampleRateHz: Int,
        usage: Int,
        bufferDurationMs: Int,
        contentType: Int = AudioAttributes.CONTENT_TYPE_SPEECH,
    ): AudioTrack {
        require(sampleRateHz in 8_000..48_000)
        require(bufferDurationMs in 40..300)
        val minimum = AudioTrack.getMinBufferSize(
            sampleRateHz,
            AudioFormat.CHANNEL_OUT_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
        )
        check(minimum > 0) { "AudioTrack format is not supported" }
        val requested = sampleRateHz * 2 * bufferDurationMs / 1000
        val track = AudioTrack.Builder()
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(usage)
                    .setContentType(contentType)
                    .build(),
            )
            .setAudioFormat(
                AudioFormat.Builder()
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setSampleRate(sampleRateHz)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .build(),
            )
            .setTransferMode(AudioTrack.MODE_STREAM)
            .setBufferSizeInBytes(max(minimum, requested))
            .setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY)
            .build()
        if (track.state != AudioTrack.STATE_INITIALIZED) {
            track.release()
            error("Could not initialize PCM AudioTrack")
        }
        return track
    }

    /** WRITE_BLOCKING may still return a partial write; preserve every byte. */
    fun writeFully(track: AudioTrack, pcm: ByteArray): Boolean {
        var offset = 0
        var zeroWrites = 0
        while (offset < pcm.size) {
            val written = track.write(
                pcm,
                offset,
                pcm.size - offset,
                AudioTrack.WRITE_BLOCKING,
            )
            if (written < 0) return false
            if (written == 0) {
                zeroWrites++
                if (zeroWrites >= 20) return false
                Thread.yield()
                continue
            }
            zeroWrites = 0
            offset += written
        }
        return true
    }
}
