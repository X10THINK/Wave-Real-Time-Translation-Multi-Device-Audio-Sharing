package com.x10think.wave

fun main() {
    check(!BluetoothCodecPolicy.shouldUseOpus(0, true, true))
    check(!BluetoothCodecPolicy.shouldUseOpus(1, true, true))
    check(!BluetoothCodecPolicy.shouldUseOpus(2, true, true))
    check(!BluetoothCodecPolicy.shouldUseOpus(3, false, true))
    check(!BluetoothCodecPolicy.shouldUseOpus(3, true, false))
    check(BluetoothCodecPolicy.shouldUseOpus(3, true, true))
    check(BluetoothCodecPolicy.shouldUseOpus(4, true, true))
    println("PASS BluetoothCodecPolicy: 3+ receiver threshold, encoder/decoder compatibility and PCM fallback")
}
