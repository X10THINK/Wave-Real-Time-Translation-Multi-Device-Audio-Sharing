package com.x10think.wave

import android.app.Activity
import android.bluetooth.*
import android.content.*
import android.os.*
import io.flutter.plugin.common.MethodChannel

/** Android owns bond confirmation. Joining still uses WAVE room authentication. */
internal class WaveBluetoothDiscovery(private val activity: Activity) {
    private val adapter get() = activity.getSystemService(BluetoothManager::class.java).adapter
    private val handler = Handler(Looper.getMainLooper())
    private val waveSlots = (1..4).map { java.util.UUID.fromString("72617665-6d65-7368-8000-00000000000$it") }.toSet()
    private val devices = linkedMapOf<String, Map<String, String>>()
    private var scanResult: MethodChannel.Result? = null
    private var bondResult: MethodChannel.Result? = null
    private var connectAfterBond: ((String) -> Unit)? = null
    private var pendingAddress: String? = null
    private var registered = false
    private val scanTimeout = Runnable { cancelScan() }
    private val bondTimeout = Runnable { finishBond(false) }
    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val device = intent.getParcelableExtra<BluetoothDevice>(BluetoothDevice.EXTRA_DEVICE)
            when (intent.action) {
                BluetoothDevice.ACTION_FOUND -> if (device != null && scanResult != null) {
                    remember(device)
                    runCatching { device.fetchUuidsWithSdp() }
                }
                BluetoothDevice.ACTION_UUID -> if (device != null && scanResult != null) remember(device)
                BluetoothAdapter.ACTION_DISCOVERY_FINISHED -> finishScan()
                BluetoothDevice.ACTION_BOND_STATE_CHANGED -> if (device?.address == pendingAddress && device != null) {
                    when (device.bondState) {
                        BluetoothDevice.BOND_BONDED -> finishBond(true)
                        BluetoothDevice.BOND_NONE -> finishBond(false)
                    }
                }
            }
        }
    }

    private fun register() {
        if (registered) return
        val filter = IntentFilter().apply {
            addAction(BluetoothDevice.ACTION_UUID)
            addAction(BluetoothDevice.ACTION_FOUND)
            addAction(BluetoothAdapter.ACTION_DISCOVERY_FINISHED)
            addAction(BluetoothDevice.ACTION_BOND_STATE_CHANGED)
        }
        if (Build.VERSION.SDK_INT >= 33) activity.registerReceiver(receiver, filter, Context.RECEIVER_EXPORTED)
        else activity.registerReceiver(receiver, filter)
        registered = true
    }

    private fun remember(device: BluetoothDevice) {
        val services = device.uuids
        val confirmed = services?.any { it.uuid in waveSlots } == true
        if (!confirmed && !services.isNullOrEmpty() && device.bondState != BluetoothDevice.BOND_BONDED) {
            devices.remove(device.address)
            return
        }
        devices[device.address] = mapOf("address" to device.address, "name" to (device.name ?: device.address),
            "service" to if (confirmed) "WAVE host" else "Unverified phone")
    }

    fun scan(result: MethodChannel.Result) {
        check(scanResult == null && bondResult == null) { "Bluetooth is busy" }
        val radio = adapter ?: error("Bluetooth unavailable")
        check(radio.isEnabled) { "Turn on Bluetooth to scan" }
        register()
        devices.clear()
        radio.bondedDevices.forEach(::remember)
        // Install the pending result before starting discovery: ACTION_FOUND or
        // ACTION_DISCOVERY_FINISHED can arrive immediately on some OEM stacks.
        scanResult = result
        val started = try { radio.startDiscovery() } catch (error: Exception) {
            scanResult = null
            throw error
        }
        if (!started) {
            scanResult = null
            throw IllegalStateException("Could not start Bluetooth discovery")
        }
        handler.postDelayed(scanTimeout, 14_000)
    }

    private fun finishScan() {
        handler.removeCallbacks(scanTimeout)
        scanResult?.success(devices.values.toList())
        scanResult = null
    }

    fun cancelScan() {
        if (scanResult != null) {
            runCatching { adapter?.cancelDiscovery() }
            finishScan()
        }
    }

    fun connect(address: String, result: MethodChannel.Result, join: (String) -> Unit) {
        check(bondResult == null) { "Pairing already in progress" }
        cancelScan()
        val peer = adapter?.getRemoteDevice(address) ?: error("Bluetooth unavailable")
        if (peer.bondState == BluetoothDevice.BOND_BONDED) {
            join(address)
            result.success(true)
            return
        }
        register()
        // Store the pending callback/address before createBond(). Android may
        // broadcast BOND_BONDED/BOND_NONE before createBond() returns.
        pendingAddress = address
        bondResult = result
        connectAfterBond = join
        val started = peer.bondState == BluetoothDevice.BOND_BONDING ||
            peer.createBond()
        if (!started) {
            pendingAddress = null
            bondResult = null
            connectAfterBond = null
            throw IllegalStateException("Could not start pairing")
        }
        handler.postDelayed(bondTimeout, 60_000)
        if (peer.bondState == BluetoothDevice.BOND_BONDED) finishBond(true)
    }

    private fun finishBond(ok: Boolean) {
        handler.removeCallbacks(bondTimeout)
        val result = bondResult ?: return
        try {
            check(ok) { "Pairing cancelled or timed out" }
            connectAfterBond?.invoke(requireNotNull(pendingAddress))
            result.success(true)
        } catch (error: Exception) {
            result.error("PAIRING", error.message, null)
        } finally {
            pendingAddress = null
            connectAfterBond = null
            bondResult = null
        }
    }

    fun leaveRoom() { cancelScan(); finishBond(false) }

    fun close() {
        cancelScan()
        finishBond(false)
        if (registered) activity.unregisterReceiver(receiver)
        registered = false
    }
}
