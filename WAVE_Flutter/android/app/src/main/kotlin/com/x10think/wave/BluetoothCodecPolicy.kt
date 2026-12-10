package com.x10think.wave

/**
 * Bluetooth-only codec selection. PCM remains the compatibility default for
 * one/two receivers and whenever any direct receiver cannot decode Opus.
 */
internal object BluetoothCodecPolicy {
    const val OPUS_MIN_RECEIVERS = 3

    fun shouldUseOpus(
        receiverCount: Int,
        hostEncoderReady: Boolean,
        allReceiversDecoderReady: Boolean,
    ): Boolean = receiverCount >= OPUS_MIN_RECEIVERS &&
        hostEncoderReady && allReceiversDecoderReady
}
