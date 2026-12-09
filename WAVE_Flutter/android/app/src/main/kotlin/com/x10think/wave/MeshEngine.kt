package com.x10think.wave

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothServerSocket
import android.bluetooth.BluetoothSocket
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.media.projection.MediaProjection
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.IOException
import java.util.UUID
import java.util.concurrent.LinkedBlockingDeque
import java.util.concurrent.TimeUnit
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong

/** Android Bluetooth Classic RFCOMM direct-only Audio Share session.
 *  The Host accepts up to four direct Receivers. Receiver-to-receiver links and
 *  Bluetooth audio/control forwarding are deliberately unsupported.
 */
internal class MeshEngine(private val context: Context, private val callback: (Map<String, Any?>) -> Unit) {
    companion object {
        // Four distinct SDP services allow up to four simultaneous Host->Receiver RFCOMM links.
        private val SLOTS = (1..4).map { i ->
            UUID.fromString("72617665-6d65-7368-8000-00000000000$i")
        }
        private const val PEER_JOIN_GRACE_MS = DirectPeerPolicy.JOIN_GRACE_MS
        // Keep each direct peer's audio backlog short; control traffic has its own queue.
        private const val QUEUE_CAPACITY = 8
        private const val CONTROL_QUEUE_CAPACITY = 24
        private const val QUALITY_SAMPLE_INTERVAL_MS = 2_000L
    }

    private val main = Handler(Looper.getMainLooper())
    private val btManager = context.getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager
    private val adapter: BluetoothAdapter? get() = btManager.adapter
    private val prefs = context.getSharedPreferences("wave_mesh", Context.MODE_PRIVATE)
    val nodeId: Long by lazy {
        val old = prefs.getLong("nodeId", 0L)
        if (old != 0L) old else UUID.randomUUID().mostSignificantBits.let { value ->
            (if (value == 0L) 1L else value).also { prefs.edit().putLong("nodeId", it).apply() }
        }
    }
    private val running = AtomicBoolean(false)
    @Volatile private var crypto: SecureEnvelope? = null
    fun inviteSecretForHost(): String = if (host && running.get()) currentInviteSecret else ""
    @Volatile private var currentInviteSecret: String = ""
    @Volatile private var globalPlaybackPaused=false
    private var lastGlobalStateMs=0L
    fun setGlobalPlaybackState(playing:Boolean) {
        check(host && running.get()) { "Host-only shared playback" }
        globalPlaybackPaused=!playing
        broadcastGlobalState()
        push()
    }
    private fun broadcastGlobalState() {
        if(!host || !running.get())return
        val action=if(globalPlaybackPaused)6 else 5
        val sequence=directRemoteSeq.incrementAndGet()
        peers.values.filter { it.verified.get() }.forEach { p->
            p.enqueue(MeshProtocol.control(nodeId,0L,sequence,action,100))
        }
        lastGlobalStateMs=SystemClock.elapsedRealtime()
    }
    private val directRemoteSeq = AtomicInteger(0)
    private val acceptedHostCommands = ConcurrentHashMap<Long,Int>()
    @Volatile private var speakerRole=0
    /** Direct verified Bluetooth peers only. Routed downstream receiver
     * controls need a separately authenticated host-identity protocol. */
    fun controlReceiver(address:String, action:String, value:Int) {
        check(host && running.get()) { "Only Host can command receiver" }
        require(action in setOf("PLAY","PAUSE","GAIN","ROLE") && value in 0..100)
        if(action=="ROLE")require(value in 0..8)
        val peer=peers[address] ?: error("Receiver has no direct Bluetooth link")
        check(peer.verified.get()) { "Peer is not verified" }
        desired.getOrPut(address){ConcurrentHashMap()}[action]=value
        val type=when(action){"PLAY"->1;"PAUSE"->2;"GAIN"->3;else->4}
        peer.enqueue(MeshProtocol.control(nodeId,peer.remoteNodeId,
            directRemoteSeq.incrementAndGet(),type,value))
    }
    private val captionInbox=TranslationCaptionWire.Inbox()
    private val captionCounter=AtomicLong(0L)
    @Volatile private var lastCaption:TranslationCaptionWire.Caption?=null

    /** Verified DIRECT Bluetooth Host->Receiver captions only. Forwarding
     * over untrusted downstream links needs separately authenticated identities. */
    fun broadcastTranslationCaption(language:String,text:String) {
        check(host && running.get()) { "Only Host can broadcast translation" }
        require(language in setOf("ta","en"))
        require(text.toByteArray(Charsets.UTF_8).size <= 360) {
            "Bluetooth captions over 360 UTF-8 bytes need smaller utterances"
        }
        val pieces=TranslationCaptionWire.split(text)
        val seq=captionCounter.incrementAndGet()
        peers.values.filter {it.verified.get()}.forEach {peer ->
            pieces.forEach {part ->
                val wire=listOf(nodeId.toString(),seq.toString(),language,
                    part.total.toString(),part.index.toString(),part.value).joinToString("|")
                peer.enqueue(MeshProtocol.Packet(MeshProtocol.TRANSLATION_CAPTION,
                    wire.toByteArray(Charsets.UTF_8)))
            }
        }
    }

    private val history = FrameHistory()
    @Volatile private var lastAudioOrigin: Long? = null
    @Volatile private var upstreamHostId: Long = 0L
    private val syncReqHistory = FrameHistory()
    private val syncSeq = AtomicInteger(0)
    private val receiverClock = ReceiverClock()
    @Volatile private var hostClockOffsetNs: Long? = null // host - receiver
    @Volatile private var syncRttMs = -1.0
    @Volatile private var lastSyncSampleMs = 0L
    @Volatile private var receivedDelayMs = AdaptivePlayoutPolicy.INITIAL_DELAY_MS
    private val waitingForSync = AtomicLong(0)
    private val directGroups = DirectGroupManager()

    private val peers = ConcurrentHashMap<String, Peer>()
    private val connecting = ConcurrentHashMap.newKeySet<String>()
    private val wantedOutgoing = ConcurrentHashMap.newKeySet<String>()
    private val lastAttempt = ConcurrentHashMap<String, Long>()
    private val failedAttempts = ConcurrentHashMap<String, Int>()
    @Volatile private var joinGraceUntilMs = 0L
    @Volatile private var lastDisconnectReason: String = ""
    @Volatile private var lastPlaybackRecoveryAtMs = 0L
    @Volatile private var playbackRecoveryAttempts = 0
    @Volatile private var firstAudioFailureReported = false
    @Synchronized private fun protectExistingLinksDuringJoin() {
        val until = SystemClock.elapsedRealtime() + PEER_JOIN_GRACE_MS
        if (until > joinGraceUntilMs) joinGraceUntilMs = until
    }
    private val listeners = arrayOfNulls<BluetoothServerSocket>(SLOTS.size)
    private val listenerLock = Any()
    private var statsThread: Thread? = null
    private var room: String = ""
    private var host = false
    private var requireApproval=false
    private var capacity=4
    private var displayName="Listener"
    private val desired=ConcurrentHashMap<String,MutableMap<String,Int>>()
    private val denied=ConcurrentHashMap.newKeySet<String>()
    private val sendEpoch = StreamEpochPolicy(UUID.randomUUID().mostSignificantBits)
    private val sendEpochLock = Any()
    private val sent = AtomicLong(0)
    private val received = AtomicLong(0)
    private val duplicates = AtomicLong(0)
    private val linkDrops = AtomicLong(0)
    private val events = ArrayDeque<String>()
    private val eventLock = Any()
    private val opus = OpusFrameCodec(bitRate = 48_000)
    @Volatile private var opusEnabled = false
    @Volatile private var localOpusEncoderReady = false
    @Volatile private var localOpusDecoderReady = false
    @Volatile private var manualOpusOverride: Boolean? = null
    private val opusEncodeFailures = AtomicLong(0L)
    private val opusDecodeFailures = AtomicLong(0L)
    private val opusEncodeConsecutiveFailures = AtomicInteger(0)
    private val opusDecodeConsecutiveFailures = AtomicInteger(0)

    /** Opus is automatic only from three direct receivers and only when every
     * connected receiver has positively advertised a working decoder. */
    @Synchronized fun setOpus(enabled:Boolean): Boolean {
        if (!host) return false
        manualOpusOverride = enabled
        if (enabled && !localOpusEncoderReady) localOpusEncoderReady = opus.startEncoder()
        updateBluetoothCodecMode("manual codec setting")
        push()
        return opusEnabled
    }

    private fun updateBluetoothCodecMode(reason: String) {
        if (!host || !running.get()) return
        val active = peers.values.filter { it.verified.get() }
        val allDecodersReady = active.isNotEmpty() && active.all { it.remoteOpusDecoderSupported }
        val requested = manualOpusOverride ?: (active.size >= BluetoothCodecPolicy.OPUS_MIN_RECEIVERS)
        val shouldUseOpus = requested && BluetoothCodecPolicy.shouldUseOpus(
            active.size, localOpusEncoderReady, allDecodersReady)
        if (shouldUseOpus == opusEnabled) return
        opusEnabled = shouldUseOpus
        // Audio packets carry their codec id, so already-queued PCM/Opus frames
        // can drain in FIFO order across a mode change. Do not flush healthy
        // Receivers' queues when the third phone joins.
        log(if (opusEnabled) {
            "Bluetooth adaptive codec switched to Opus for ${active.size} compatible direct Receivers ($reason)"
        } else {
            "Bluetooth adaptive codec using PCM compatibility mode ($reason)"
        })
        push()
    }
    // Never encode, encrypt, or send on AudioRecord / Media3 rendering threads.
    private data class QueuedPcm(val pcm:ByteArray,val capturedNs:Long)
    private val outgoingAudio = LinkedBlockingDeque<QueuedPcm>(6)
    private val droppedSenderFrames=AtomicLong(0)
    private var uplinkThread: Thread? = null
    private val audio = AudioPipeline(context, maxQueuedFrames = 12) { pcm, capturedNs -> queueAudio(pcm, capturedNs) }
    private fun queueAudio(pcm: ByteArray, capturedNs: Long) {
        if(!running.get() || !host)return
        val item=QueuedPcm(pcm,capturedNs)
        if(!outgoingAudio.offerLast(item)) {
            outgoingAudio.pollFirst();droppedSenderFrames.incrementAndGet();outgoingAudio.offerLast(item)
        }
    }
    private fun startUplinkWorker() {
        uplinkThread = Thread({
            while(running.get()) {
                val pcm=try {outgoingAudio.poll(200,TimeUnit.MILLISECONDS)}
                    catch (_:InterruptedException) {break} ?: continue
                if(SystemClock.elapsedRealtimeNanos()-pcm.capturedNs>150_000_000L) {
                    droppedSenderFrames.incrementAndGet();continue
                }
                if(running.get() && host) emitMicAudio(pcm.pcm,pcm.capturedNs)
            }
        }, "WAVEMeshEngineAudioSender").apply {isDaemon=true;start()}
    }
    /** Global Stop Playback keeps the room alive and stops the current source.
     * The receiver jitter buffer drains, then becomes silent. */
    fun stopSharedAudio() {
        check(host && running.get()) { "Only Host can stop shared playback" }
        WaveInternalMediaTap.detachSink(internalMediaSink)
        outgoingAudio.clear()
        peers.values.forEach { it.discardQueuedAudio() }
        audio.stopCapture()
        audio.releaseInternalMedia()
        // Keep the room alive, but tell Receivers the media source was
        // intentionally stopped. Otherwise they can remain green/Connected
        // while waiting forever for frames that the Host no longer emits.
        setGlobalPlaybackState(false)
        push()
    }
    /** Media seek/stop creates a new stream epoch. Receiver detects origin change
     * and flushes old PCM/jitter buffer instead of playing pre-seek audio. */
    fun mediaDiscontinuity() = synchronized(sendEpochLock) {
        if(!running.get() || !host)return
        outgoingAudio.clear()
        peers.values.forEach { it.discardQueuedAudio() }
        sendEpoch.reset(
            UUID.randomUUID().mostSignificantBits,
            SystemClock.elapsedRealtimeNanos(),
        )
        val reset=MeshProtocol.control(nodeId,0L,directRemoteSeq.incrementAndGet(),7,100)
        peers.values.filter{it.verified.get()}.forEach {it.enqueue(reset)}
        push()
    }
    private val internalMediaSink: (ByteArray, Long) -> Unit = { pcm, capturedNs ->
        audio.acceptInternalMedia(pcm, capturedNs)
    }
    private val internalMediaSinkAttached: Boolean
        get() = WaveInternalMediaTap.hasSink(internalMediaSink)
    @Synchronized fun setInternalMedia(enabled: Boolean) {
        check(host && running.get()) {"Only the active host may share imported media"}
        // Repeated Play after Pause must NOT flush/recreate the source. Only a
        // genuine source transition resets the tap and the encoder queue.
        if(enabled && internalMediaSinkAttached && audio.sourceKind=="internalMedia") return
        if(!enabled && !internalMediaSinkAttached && audio.sourceKind!="internalMedia") return
        WaveInternalMediaTap.detachSink(internalMediaSink)
        outgoingAudio.clear()
        if(enabled) {
            audio.useInternalMedia()
            WaveInternalMediaTap.setSink(internalMediaSink)
        } else audio.releaseInternalMedia()
        setGlobalPlaybackState(enabled)
        push()
    }
    @Volatile private var lastSyncRequestMs = 0L

    fun isRunning() = running.get()

    fun permissions(isHost: Boolean): Array<String> = buildList {
        if (Build.VERSION.SDK_INT >= 31) add(Manifest.permission.BLUETOOTH_CONNECT)
        if (isHost) add(Manifest.permission.RECORD_AUDIO)
    }.toTypedArray()

    fun hasPermissions(isHost: Boolean) = permissions(isHost).all {
        context.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED
    }

    fun bluetoothReady() = adapter?.isEnabled == true

    @SuppressLint("MissingPermission")
    fun pairedDevices(): List<Map<String, String>> {
        check(context.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED || Build.VERSION.SDK_INT < 31) {
            "Bluetooth permission not granted"
        }
        return (adapter?.bondedDevices ?: emptySet()).map { d ->
            mapOf("name" to (d.name ?: "Android device"), "address" to d.address)
        }.sortedBy { it["name"] }
    }

    @Volatile private var selectedHost: String? = null

    @Synchronized private fun resetUpstreamState() {
        upstreamHostId = 0L
        receiverClock.clear()
        hostClockOffsetNs = null
        syncRttMs = -1.0
        lastSyncSampleMs = 0L
        lastAudioOrigin = null
        history.clear()
        acceptedHostCommands.clear()
        audio.resetPlaybackStream()
        opus.closeDecoder()
        localOpusDecoderReady = !host && running.get() && opus.startDecoder()
        opusDecodeConsecutiveFailures.set(0)
    }

    @Synchronized fun start(roomCode: String, isHost: Boolean, invite: String, approval:Boolean=false, maxUsers:Int=10, userName:String="Listener") {
        check(!running.get()) { "Stop current session first" }
        check(hasPermissions(false)) { "Required Bluetooth permission missing" }
        check(bluetoothReady()) { "Enable Bluetooth in Android Settings" }
        val normalized = roomCode.trim().uppercase()
        require(normalized.matches(Regex("[A-Z0-9-]{4,12}"))) { "Room code must be 4-12 letters/numbers" }
        selectedHost = null
        room = normalized
        requireApproval=approval;capacity=maxUsers.coerceIn(1,4);displayName=userName.take(40);desired.clear();denied.clear()
        directGroups.clear()
        globalPlaybackPaused=false;lastGlobalStateMs=0L
        audio.beginSession()
        audio.playbackEnabled=true;audio.volume=.8f
        audio.sessionPlaybackEnabled=true
        crypto = SecureEnvelope(invite, normalized)
        currentInviteSecret = if (isHost) invite else ""
        host = isHost
        // Probe the local platform codec once per session. The Host probes an
        // encoder; each Receiver probes a decoder. No Opus frame is sent until
        // every active direct Receiver has positively advertised support.
        opus.close()
        localOpusEncoderReady = if (host) opus.startEncoder() else false
        localOpusDecoderReady = if (!host) opus.startDecoder() else false
        opusEnabled = false
        manualOpusOverride = null
        opusEncodeFailures.set(0L); opusDecodeFailures.set(0L)
        opusEncodeConsecutiveFailures.set(0); opusDecodeConsecutiveFailures.set(0)
        captionInbox.clear();captionCounter.set(0L);lastCaption=null
        sendEpoch.reset(
            UUID.randomUUID().mostSignificantBits,
            SystemClock.elapsedRealtimeNanos(),
        )
        sent.set(0); received.set(0); duplicates.set(0); linkDrops.set(0)
        receivedDelayMs=AdaptivePlayoutPolicy.INITIAL_DELAY_MS;audio.decodedFrames.set(0)
        history.clear(); syncReqHistory.clear()
        lastAudioOrigin=null;upstreamHostId=0L
        receiverClock.clear()
        hostClockOffsetNs = if (host) 0L else null
        syncRttMs = -1.0; lastSyncSampleMs = 0L; lastSyncRequestMs = 0L
        audio.droppedPlayback.set(0);audio.latePlayback.set(0);audio.underruns.set(0)
        audio.resetPlaybackDiagnostics()
        waitingForSync.set(0)
        synchronized(eventLock) { events.clear() }
        failedAttempts.clear();lastAttempt.clear()
        acceptedHostCommands.clear();directRemoteSeq.set(0);speakerRole=0
        audio.hostPlaybackEnabled=true;audio.hostVolume=1.0f
        joinGraceUntilMs = 0L
        lastDisconnectReason = ""
        lastPlaybackRecoveryAtMs = 0L
        playbackRecoveryAttempts = 0
        firstAudioFailureReported = false
        running.set(true)
        if (host) startUplinkWorker()
        try {
            if (!host) audio.startPlayback()
            // Only the Host opens RFCOMM server sockets. Receivers are dial-only:
            // this makes receiver-to-receiver Bluetooth admission impossible.
            if (host) SLOTS.indices.forEach { startSlot(it) }
            statsThread = Thread({
                while (running.get()) {
                    val now = SystemClock.elapsedRealtime()
                    for (p in peers.values) {
                        // Joining another phone can temporarily stall the radio, SDP and RFCOMM.
                        // Never tear down A↔B merely because D is joining B. Keep sockets
                        // independently alive while the radio is establishing peer links.
                        if (p.verified.get() && DirectPeerPolicy.shouldClose(
                                now, p.lastHeardMs, p.writingSinceMs, joinGraceUntilMs)) {
                            val why = if (p.writingSinceMs > 0 &&
                                now - p.writingSinceMs >= DirectPeerPolicy.WRITE_STALL_MS)
                                "stalled RFCOMM writer" else "peer heartbeat timeout"
                            p.close("watchdog: $why")
                            continue
                        }
                        // PING/PONG are best-effort, never preempt a live audio frame.
                        if (p.verified.get() && now - p.lastPingAtMs >= 3_000L) {
                            p.lastPingAtMs = now
                            val pingNow = SystemClock.elapsedRealtimeNanos()
                            // Receivers repeat their codec capability with the
                            // normal heartbeat so a temporarily dropped first
                            // advertisement cannot leave the Host on PCM forever.
                            val pingToken = if (host) pingNow else
                                MeshProtocol.codecCapabilityPingToken(pingNow, localOpusDecoderReady)
                            p.enqueue(MeshProtocol.Packet(MeshProtocol.PING,
                                MeshProtocol.millisToken(pingToken)))
                        }
                    }
                    if (!host && peers.values.any { it.verified.get() } &&
                        SystemClock.elapsedRealtime() - lastSyncRequestMs >= 2_000L) {
                        sendClockSyncRequest()
                        lastSyncRequestMs = SystemClock.elapsedRealtime()
                    }
                    if (!host && selectedHost?.let { peers[it]?.verified?.get() } == true &&
                        audio.recoverFirstAudioTimeout(now)) {
                        receiverClock.clear()
                        hostClockOffsetNs = null
                        lastSyncRequestMs = 0L
                        sendClockSyncRequest()
                        log("Bluetooth receiver has no first audio frame; local clock/playback re-primed")
                    }
                    if (!host && selectedHost?.let { peers[it]?.verified?.get() } == true && audio.hasReceivedFirstAudio()) {
                        firstAudioFailureReported = false
                    } else if (!host && selectedHost?.let { peers[it]?.verified?.get() } == true &&
                        audio.firstAudioRecoveryCount() >= 3 && !firstAudioFailureReported) {
                        firstAudioFailureReported = true
                        log("Bluetooth receiver is connected but has no first audio after three local recovery attempts. Check Host playback and this phone's output route.")
                    }
                    if (!host && selectedHost?.let { peers[it]?.verified?.get() } == true &&
                        !audio.isPlaybackRunning && playbackRecoveryAttempts < 3 &&
                        now - lastPlaybackRecoveryAtMs >= 3_000L) {
                        lastPlaybackRecoveryAtMs = now
                        playbackRecoveryAttempts++
                        try {
                            audio.recoverPlayback()
                            log("Receiver AudioTrack recovered (attempt $playbackRecoveryAttempts)")
                        } catch (failure: Exception) {
                            log("Receiver AudioTrack recovery failed: ${failure.message}")
                        }
                    }
                    if (!host && selectedHost?.let { peers[it]?.verified?.get() } == true &&
                        audio.recoverNetworkStall(SystemClock.elapsedRealtime())) {
                        receiverClock.clear()
                        sendClockSyncRequest()
                        log("Bluetooth audio stalled; refreshing clock and playout timeline")
                    }
                    // Bluetooth is direct-only: the Receiver is the sole reconnect owner.
                    if (!host) {
                        for (address in wantedOutgoing) {
                            if (!peers.containsKey(address) && !connecting.contains(address)) {
                                val last = lastAttempt[address] ?: 0L
                                val retryMs = DirectPeerPolicy.reconnectDelayMs(
                                    failedAttempts[address] ?: 0, address.hashCode())
                                if (SystemClock.elapsedRealtime() - last >= retryMs) connectTo(address, false)
                            }
                        }
                    }
                    if (host) {
                        val active = peers.values.filter { it.verified.get() }
                        for (peer in active) {
                            if (now - peer.lastQualitySampleMs >= QUALITY_SAMPLE_INTERVAL_MS) {
                                val totalDrops = peer.audioDrops.get()
                                val delta = (totalDrops - peer.lastAudioDropSample).coerceAtLeast(0L)
                                peer.lastAudioDropSample = totalDrops
                                peer.recentAudioDrops = delta
                                peer.playoutDelayMs = AdaptivePlayoutPolicy.bluetoothDelay(
                                    peer.playoutDelayMs, delta, peer.pendingQueueSize(), peer.rttMs)
                                peer.lastQualitySampleMs = now
                            }
                        }
                        val health = active.map { peer ->
                            DirectGroupManager.PeerHealth(
                                peer.address, peer.groupId, peer.verifiedAtMs, peer.clockSyncSeen,
                                peer.rttMs, peer.pendingQueueSize(), peer.recentAudioDrops)
                        }
                        directGroups.rebalance(health, now)?.let { migration ->
                            peers[migration.address]?.groupId = migration.to
                            log("Adaptive direct groups: ${migration.from}→${migration.to}; 2+2 balanced")
                        }
                    }
                    if(host && SystemClock.elapsedRealtime()-lastGlobalStateMs>3_500L) {
                        broadcastGlobalState()
                        desired.forEach {(address,values)->if(peers[address]?.verified?.get()==true)values.forEach {(op,value)->controlReceiver(address,op,value)}}
                    }
                    // A neighbor connection is not proof that the Host is still reachable.
                    if(!host && SystemClock.elapsedRealtime()-lastSyncSampleMs>7000L)hostClockOffsetNs=null
                    peers.values.filter{!it.verified.get() && SystemClock.elapsedRealtime()-it.lastHeardMs>30000L}.forEach{it.close("Join timed out")}
                    push()
                    try { Thread.sleep(1000) } catch (_: InterruptedException) { break }
                }
            }, "MeshStatistics").apply { start() }
            log(if (host) "HOST ready. Connect peers, then Start microphone." else "RECEIVER ready. Connect to nearby paired phones.")
        } catch (t: Throwable) {
            stop()
            throw t
        }
    }

    @Synchronized fun stop() {
        if (!running.getAndSet(false)) return
        // First shut down audio; then terminate all socket readers/writers/listener slots.
        WaveInternalMediaTap.detachSink(internalMediaSink)
        outgoingAudio.clear()
        droppedSenderFrames.set(0)
        uplinkThread?.interrupt();uplinkThread=null
        audio.stopAll()
        opus.close();opusEnabled=false
        localOpusEncoderReady=false;localOpusDecoderReady=false;manualOpusOverride=null
        opusEncodeConsecutiveFailures.set(0);opusDecodeConsecutiveFailures.set(0)
        crypto = null; currentInviteSecret = ""
        synchronized(listenerLock) {
            listeners.forEachIndexed { slot, server ->
                try { server?.close() } catch (_: Exception) {}
                listeners[slot] = null
            }
        }
        peers.values.toList().forEach { it.close("session stopped") }
        peers.clear()
        wantedOutgoing.clear()
        failedAttempts.clear();lastAttempt.clear()
        directGroups.clear()
        connecting.clear()
        statsThread?.interrupt()
        statsThread = null
        log("Session ended")
        push()
    }

    @SuppressLint("MissingPermission")
    private fun startSlot(slot: Int) {
        Thread({
            while (running.get()) {
                var server: BluetoothServerSocket? = null
                try {
                    server = adapter?.listenUsingRfcommWithServiceRecord("WAVE Direct ${slot + 1}", SLOTS[slot])
                        ?: throw IOException("No Bluetooth adapter")
                    synchronized(listenerLock) { if (running.get()) listeners[slot] = server }
                    if (!running.get()) { server.close(); break }
                    val socket = server.accept()
                    protectExistingLinksDuringJoin()
                    try { server.close() } catch (_: Exception) {}
                    synchronized(listenerLock) { if (listeners[slot] === server) listeners[slot] = null }
                    if (!running.get()) { socket.close(); break }
                    val peer = attach(socket, inboundSlot = slot)
                    // This RFCOMM service UUID/slot is occupied until its accepted socket dies.
                    while (running.get() && peer != null && peer.alive.get()) {
                        try { Thread.sleep(250) } catch (_: InterruptedException) { break }
                    }
                } catch (e: Exception) {
                    if (running.get()) log("Accept slot ${slot + 1}: ${e.message}")
                } finally {
                    try { server?.close() } catch (_: Exception) {}
                    synchronized(listenerLock) { if (listeners[slot] === server) listeners[slot] = null }
                }
                if (running.get()) try { Thread.sleep(250) } catch (_: InterruptedException) { break }
            }
        }, "MeshAccept$slot").start()
    }

    @SuppressLint("MissingPermission")
    @Synchronized fun connectTo(address: String, manual: Boolean = true) {
        check(running.get()) { "Start a session before connecting" }
        check(!host) { "Host accepts direct Receiver connections; only Receivers dial the Host" }
        require(BluetoothAdapter.checkBluetoothAddress(address)) { "Invalid device address" }
        if (manual && selectedHost != address) {
            check(peers.values.none { it.verified.get() }) { "Already connected to a Host. Disconnect before selecting another Host." }
            val previous = selectedHost
            selectedHost = address
            resetUpstreamState()
            if (previous != null) {
                wantedOutgoing.remove(previous)
                peers[previous]?.close("Host selection changed")
            }
        }
        if (selectedHost != address) return
        if (manual) {
            wantedOutgoing.add(address)
            failedAttempts.remove(address) // explicit user retry overrides backoff
        }
        if (peers.containsKey(address) || !connecting.add(address)) return
        // Only user-initiated new joins extend the grace window. Automatic
        // retries must not renew grace forever and suppress dead-link recovery.
        if (manual) protectExistingLinksDuringJoin()
        lastAttempt[address] = SystemClock.elapsedRealtime()
        Thread({
            try {
                val device = adapter?.getRemoteDevice(address) ?: throw IOException("Bluetooth unavailable")
                try { adapter?.cancelDiscovery() } catch (_: Exception) {}
                var connected = false
                var error: String = "No open RFCOMM slot"
                for (slot in SLOTS) {
                    if (!running.get() || peers.containsKey(address)) break
                    var socket: BluetoothSocket? = null
                    try {
                        socket = device.createRfcommSocketToServiceRecord(slot)
                        socket.connect()
                        if (running.get()) {
                            if (attach(socket, null) != null) connected = true else socket.close()
                        } else socket.close()
                        if (connected) break
                    } catch (t: Exception) {
                        error = t.message ?: "Connection refused"
                        try { socket?.close() } catch (_: Exception) {}
                    }
                }
                if (!connected && running.get() && !peers.containsKey(address)) {
                    failedAttempts.merge(address, 1) { prev, delta ->
                        (prev + delta).coerceAtMost(5)
                    }
                    log("Connect $address failed: $error")
                }
            } finally {
                connecting.remove(address)
                push()
            }
        }, "MeshConnect-${address.takeLast(5)}").start()
    }

    @Synchronized fun approve(address:String,allow:Boolean) {
        check(host && running.get())
        val peer=peers[address]?:return
        if (!peer.helloReceived || peer.verified.get()) return
        if (!allow || peers.values.count { it.verified.get() } >= capacity.coerceAtMost(4)) {
            denied.add(address)
            peer.close("Host denied request or room full")
            return
        }
        peer.verified.set(true)
        peer.verifiedAtMs = SystemClock.elapsedRealtime()
        peer.groupId = directGroups.add(address)
        peer.enqueue(MeshProtocol.Packet(MeshProtocol.ADMITTED,
            java.nio.ByteBuffer.allocate(9).put(if(requireApproval) 1.toByte() else 0.toByte())
                .putLong(nodeId).array()))
        log("Admitted direct Receiver $address (Group ${peer.groupId})")
        updateBluetoothCodecMode("receiver admitted")
        broadcastGlobalState();push()
    }
    @Synchronized fun blockPeer(address: String) {
        check(host)
        denied.add(address)
        disconnect(address)
    }

    fun disconnect(address: String) {
        wantedOutgoing.remove(address)
        peers[address]?.close("user disconnected peer")
        push()
    }

    @SuppressLint("MissingPermission")
    private fun attach(socket: BluetoothSocket, inboundSlot: Int?): Peer? {
        val address = try { socket.remoteDevice.address } catch (_: Exception) { socket.close(); return null }
        // Host accepts inbound connections on its four slots. A Receiver may
        // only own one outbound socket to the explicitly selected Host.
        if ((host && inboundSlot == null) ||
            (!host && (address != selectedHost || inboundSlot != null))) {
            socket.close()
            return null
        }
        val peer = Peer(socket, address, inboundSlot)
        val existing = peers.putIfAbsent(address, peer)
        if (existing != null) {
            // Two simultaneous dials to same phone: keep one socket, never double-play.
            try { socket.close() } catch (_: Exception) {}
            return null
        }
        if (host) protectExistingLinksDuringJoin()
        peer.launch()
        log("Linked $address; validating room...")
        push()
        return peer
    }

    private inner class Peer(
        val socket: BluetoothSocket,
        val address: String,
        val inboundSlot: Int?
    ) {
        val alive = AtomicBoolean(true)
        val verified = AtomicBoolean(false)
        private val outbox = DirectPeerOutbox<MeshProtocol.Packet>(QUEUE_CAPACITY, CONTROL_QUEUE_CAPACITY)
        @Volatile var writingSinceMs=0L
        @Volatile var lastPingAtMs=0L
        val dropped = AtomicLong(0)
        val controlDrops = AtomicLong(0)
        @Volatile var remoteNodeId = 0L
        @Volatile var remoteHost=false
        @Volatile var remoteName="Listener"
        @Volatile var helloReceived=false
        @Volatile var rttMs = -1.0
        @Volatile var lastHeardMs = SystemClock.elapsedRealtime()
        @Volatile var verifiedAtMs = 0L
        @Volatile var clockSyncSeen = false
        @Volatile var groupId = "A"
        @Volatile var playoutDelayMs = AdaptivePlayoutPolicy.INITIAL_DELAY_MS
        @Volatile var lastQualitySampleMs = SystemClock.elapsedRealtime()
        @Volatile var lastAudioDropSample = 0L
        @Volatile var recentAudioDrops = 0L
        @Volatile var remoteOpusDecoderSupported = false
            private set
        private val codecQueueLock = Any()

        fun updateDecoderCapability(supported: Boolean): Boolean = synchronized(codecQueueLock) {
            if (remoteOpusDecoderSupported == supported) return@synchronized false
            remoteOpusDecoderSupported = supported
            // Clear only this Receiver's unsent audio after decoder loss.
            if (!supported) discardQueuedAudio()
            true
        }

        fun enqueueAudio(
            origin: Long, sequence: Int, timestampNs: Long, delay: Int,
            pcm: ByteArray, encoded: ByteArray?,
        ) = synchronized(codecQueueLock) {
            val selected = encoded?.takeIf { remoteOpusDecoderSupported }
            val codec = if (selected == null) 0 else 1
            enqueue(MeshProtocol.audio(origin, sequence, 0, timestampNs, delay,
                selected ?: pcm, codec))
        }
        val audioDrops = AtomicLong(0L)
        val writerPackets = AtomicLong(0L)
        val writerBytes = AtomicLong(0L)
        val writerSlowWrites = AtomicLong(0L)
        @Volatile var writerMaxDurationMs = 0L
        @Volatile var lastSuccessfulWriteMs = 0L
        fun pendingQueueSize(): Int = outbox.regularSize()
        fun controlQueueSize(): Int = outbox.controlSize()
        fun discardQueuedAudio() {
            outbox.discardAudio()
        }

        fun enqueue(packet: MeshProtocol.Packet) {
            if (!alive.get()) return
            val kind = when (packet.kind) {
                MeshProtocol.HELLO, MeshProtocol.ADMITTED, MeshProtocol.REMOTE_CONTROL -> DirectPeerOutbox.Kind.CONTROL
                MeshProtocol.SYNC_REQ, MeshProtocol.SYNC_REPLY -> DirectPeerOutbox.Kind.SYNC
                MeshProtocol.AUDIO -> DirectPeerOutbox.Kind.AUDIO
                else -> DirectPeerOutbox.Kind.BEST_EFFORT
            }
            val result = outbox.offer(DirectPeerOutbox.Item(packet, kind, SystemClock.elapsedRealtime()))
            if (result != DirectPeerOutbox.Offer.DROPPED && result != DirectPeerOutbox.Offer.REPLACED) return
            when (kind) {
                DirectPeerOutbox.Kind.CONTROL, DirectPeerOutbox.Kind.SYNC -> {
                    controlDrops.incrementAndGet()
                    if (result == DirectPeerOutbox.Offer.DROPPED) log("Direct peer control backlog full on $address")
                }
                DirectPeerOutbox.Kind.AUDIO -> {
                    dropped.incrementAndGet()
                    audioDrops.incrementAndGet()
                    linkDrops.incrementAndGet()
                }
                DirectPeerOutbox.Kind.BEST_EFFORT -> dropped.incrementAndGet()
            }
        }

        fun launch() {
            // Enqueue HELLO before either socket thread starts. A fast child must
            // never receive ADMITTED before it has parsed its parent's HELLO.
            enqueue(MeshProtocol.greeting(room, nodeId, host, displayName))
            Thread({
                try {
                    try { android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_AUDIO) }
                    catch (_: Exception) { }
                    val stream = DataOutputStream(socket.outputStream)
                    while (running.get() && alive.get()) {
                        val queued = outbox.take() ?: break
                        // Do not transmit pre-join or pre-seek queued PCM late.
                        if (queued.packet.kind == MeshProtocol.AUDIO &&
                            DirectPeerPolicy.audioExpired(SystemClock.elapsedRealtime(),
                                queued.enqueuedMs)) {
                            dropped.incrementAndGet()
                            audioDrops.incrementAndGet()
                            linkDrops.incrementAndGet()
                            continue
                        }
                        val packet=queued.packet
                        val sendPacket = if (host && packet.kind == MeshProtocol.SYNC_REPLY) {
                            val sync = MeshProtocol.parseSyncReply(packet.data)
                            MeshProtocol.syncReply(sync.requester, sync.requestSeq,
                                sync.t1, sync.t2, SystemClock.elapsedRealtimeNanos(), 0)
                        } else packet
                        // The encrypted blob is length-prefixed; plaintext never crosses RFCOMM.
                        val raw = java.io.ByteArrayOutputStream().also {
                            MeshProtocol.write(DataOutputStream(it), sendPacket)
                        }.toByteArray()
                        val sealed = crypto?.seal(raw) ?: break
                        val writeStartedNs = SystemClock.elapsedRealtimeNanos()
                        writingSinceMs=SystemClock.elapsedRealtime()
                        // Send the length prefix and encrypted payload in one
                        // socket write to reduce per-frame RFCOMM/JNI overhead.
                        val framed = ByteArray(sealed.size + 2)
                        framed[0] = (sealed.size ushr 8).toByte()
                        framed[1] = sealed.size.toByte()
                        System.arraycopy(sealed, 0, framed, 2, sealed.size)
                        stream.write(framed)
                        stream.flush()
                        val writeDurationMs = (SystemClock.elapsedRealtimeNanos() - writeStartedNs) / 1_000_000L
                        writerPackets.incrementAndGet()
                        writerBytes.addAndGet(framed.size.toLong())
                        lastSuccessfulWriteMs = SystemClock.elapsedRealtime()
                        if (writeDurationMs > writerMaxDurationMs) writerMaxDurationMs = writeDurationMs
                        if (writeDurationMs >= 20L) writerSlowWrites.incrementAndGet()
                        writingSinceMs=0L
                    }
                } catch (e: Exception) {
                    if (running.get()) log("Writer $address: ${e.message}")
                    close("writer failed: ${e.javaClass.simpleName}")
                } finally { close("writer ended") }
            }, "MeshWriter-${address.takeLast(5)}").start()

            Thread({
                try {
                    val stream = DataInputStream(socket.inputStream)
                    while (running.get() && alive.get()) {
                        val length = stream.readUnsignedShort()
                        if(length !in 33..4096) throw IOException("Invalid secure Bluetooth frame size")
                        val sealed = ByteArray(length)
                        stream.readFully(sealed)
                        val raw = crypto?.open(sealed) ?: break
                        val packet = MeshProtocol.read(DataInputStream(raw.inputStream()))
                        lastHeardMs = SystemClock.elapsedRealtime()
                        when (packet.kind) {
                            MeshProtocol.HELLO -> {
                                val hello = MeshProtocol.parseGreeting(packet.data)
                                if (helloReceived || hello.room != room || hello.nodeId == nodeId || (host && hello.host)) {
                                    throw IOException("Wrong room or duplicate host")
                                }
                                remoteHost=hello.host;remoteName=hello.name;helloReceived=true
                                remoteNodeId = hello.nodeId
                                failedAttempts.remove(address)
                                if (host) {
                                    if (address in denied ||
                                        peers.values.count { it.verified.get() } >= capacity.coerceAtMost(4)) {
                                        close("Room full or access denied"); continue
                                    }
                                    if (requireApproval) {
                                        log("Join request from ${hello.name}")
                                        push()
                                        continue
                                    }
                                    approve(address, true)
                                    if (!verified.get()) continue
                                    // approve() registers the peer in the logical direct groups.
                                } else {
                                    // A Receiver can authenticate only the selected Host.
                                    // No inbound child or receiver-as-parent connection is accepted.
                                    if (!hello.host || address != selectedHost || inboundSlot != null) {
                                        close("Bluetooth Audio Share accepts only the selected Host directly")
                                        continue
                                    }
                                    continue // wait for Host ADMITTED
                                }
                                verified.set(true)
                                verifiedAtMs = SystemClock.elapsedRealtime()
                                protectExistingLinksDuringJoin()
                                if (host) {
                                    groupId = directGroups.add(address)
                                    log("Verified direct Receiver $address in room $room (Group $groupId)")
                                    broadcastGlobalState()
                                }
                            }
                            MeshProtocol.ADMITTED -> {
                                if (!host && address == selectedHost && helloReceived && remoteHost) {
                                    upstreamHostId = if (packet.data.size >= 9)
                                        java.nio.ByteBuffer.wrap(packet.data, 1, 8).long
                                        else remoteNodeId
                                    verified.set(true)
                                    verifiedAtMs = SystemClock.elapsedRealtime()
                                    wantedOutgoing.add(address)
                                    failedAttempts.remove(address)
                                    protectExistingLinksDuringJoin()
                                    // Advertise this Receiver's actual decoder
                                    // capability to the Host. Legacy peers send
                                    // ordinary PING timestamps and stay on PCM.
                                    val capabilityToken = MeshProtocol.codecCapabilityPingToken(
                                        SystemClock.elapsedRealtimeNanos(), localOpusDecoderReady)
                                    enqueue(MeshProtocol.Packet(MeshProtocol.PING,
                                        MeshProtocol.millisToken(capabilityToken)))
                                    sendClockSyncRequest()
                                    lastSyncRequestMs = SystemClock.elapsedRealtime()
                                    push()
                                }
                            }
                            MeshProtocol.TRANSLATION_CAPTION -> if(verified.get() && !host && remoteHost) {
                                val fields=packet.data.toString(Charsets.UTF_8).split('|',limit=6)
                                if(fields.size==6 && fields[0]==remoteNodeId.toString()){
                                    val seq=fields[1].toLongOrNull()
                                    val count=fields[3].toIntOrNull()
                                    val index=fields[4].toIntOrNull()
                                    if(seq!=null && count!=null && index!=null){
                                        val caption=captionInbox.accept(seq,fields[2],count,index,fields[5])
                                        if(caption!=null){lastCaption=caption;push()}
                                    }
                                }
                            }
                            MeshProtocol.AUDIO -> if (verified.get()) processAudio(this, packet.data)
                            MeshProtocol.PING -> if (verified.get()) {
                                if (host) {
                                    val capability = MeshProtocol.opusDecoderCapability(
                                        MeshProtocol.parseToken(packet.data))
                                    if (capability != null && updateDecoderCapability(capability)) {
                                        updateBluetoothCodecMode("receiver codec capability")
                                    }
                                }
                                enqueue(MeshProtocol.Packet(MeshProtocol.PONG, packet.data))
                            }
                            MeshProtocol.PONG -> if (verified.get()) {
                                val sentAt = MeshProtocol.pingTimestamp(MeshProtocol.parseToken(packet.data))
                                val elapsed = SystemClock.elapsedRealtimeNanos() - sentAt
                                if (elapsed >= 0) rttMs = elapsed / 1_000_000.0
                            }
                            MeshProtocol.SYNC_REQ -> if (verified.get()) processSyncRequest(this, packet.data)
                            MeshProtocol.SYNC_REPLY -> if (verified.get()) processSyncReply(this, packet.data)
                            MeshProtocol.REMOTE_CONTROL -> if (verified.get()) {
                                val c=MeshProtocol.parseControl(packet.data)
                                // Accept Host-issued commands only from the verified direct Host link.
                                if(!host && address==selectedHost && upstreamHostId!=0L &&
                                    (c.target==nodeId || (c.target==0L && c.action in 5..7)) &&
                                    c.origin==upstreamHostId) {
                                    val prev=acceptedHostCommands[c.origin]?:-1
                                    if(c.seq>prev) {
                                        acceptedHostCommands[c.origin]=c.seq
                                        when(c.action) {
                                            1->audio.hostPlaybackEnabled=true
                                            2->audio.hostPlaybackEnabled=false
                                            3->audio.hostVolume=c.gainPercent/100f
                                            4->if(c.gainPercent in 0..8)speakerRole=c.gainPercent
                                            5->{globalPlaybackPaused=false;audio.sessionPlaybackEnabled=true}
                                            6->{globalPlaybackPaused=true;audio.sessionPlaybackEnabled=false}
                                            7->{
                                                history.clear();lastAudioOrigin=null
                                                audio.resetPlaybackStream();opus.closeDecoder()
                                                // Invalidate stale pre-seek PCM on this Receiver only.
                                            }
                                        }
                                        push()
                                    }
                                }
                            }
                            else -> throw IOException("Unknown packet type")
                        }
                    }
                } catch (e: Exception) {
                    if (running.get()) log("Link $address lost: ${e.message}")
                    close("reader failed: ${e.javaClass.simpleName}")
                } finally { close("reader ended") }
            }, "MeshReader-${address.takeLast(5)}").start()
        }

        fun close(reason: String = "connection closed") {
            if (!alive.compareAndSet(true, false)) return
            verified.set(false)
            outbox.close()
            if (running.get()) lastDisconnectReason = "$address: $reason"
            writingSinceMs=0L
            try { socket.close() } catch (_: Exception) {}
            peers.remove(address, this)
            if (host) {
                directGroups.remove(address)
                updateBluetoothCodecMode("receiver disconnected")
            }
            if (!host && address == selectedHost) resetUpstreamState()
            if (running.get()) log("Disconnected direct peer $address ($reason); ${peers.size} direct links remain")
            push()
        }
    }

    /** Four-timestamp clock handshake directly between one Receiver and the Host. */
    private fun sendClockSyncRequest() {
        val seq = syncSeq.incrementAndGet()
        val now = SystemClock.elapsedRealtimeNanos()
        syncReqHistory.firstTime(nodeId, seq)
        selectedHost?.let { peers[it] }?.takeIf { it.verified.get() }?.enqueue(
            MeshProtocol.syncRequest(nodeId, seq, now, 0))
    }

    private fun processSyncRequest(from: Peer, data: ByteArray) {
        val req = MeshProtocol.parseSyncRequest(data)
        // Hop fields remain in the shared LAN wire format, but Bluetooth accepts
        // only Host-direct packets. Non-zero hops are rejected, never forwarded.
        if (req.hops != 0 || !host || !from.verified.get() ||
            !syncReqHistory.firstTime(req.requester, req.requestSeq)) return
        from.clockSyncSeen = true
        val t2 = SystemClock.elapsedRealtimeNanos()
        val t3 = SystemClock.elapsedRealtimeNanos()
        from.enqueue(MeshProtocol.syncReply(req.requester, req.requestSeq, req.t1, t2, t3, 0))
    }

    private fun processSyncReply(from: Peer, data: ByteArray) {
        val rep = MeshProtocol.parseSyncReply(data)
        if (rep.hops != 0 || rep.requester != nodeId || host) return
        if (from.address != selectedHost || !from.verified.get()) return
        val estimate = ClockMath.estimate(rep.t1, rep.t2, rep.t3,
            SystemClock.elapsedRealtimeNanos()) ?: return
        val now = SystemClock.elapsedRealtime()
        val delay = estimate.rttNanos / 1_000_000.0
        val time = SystemClock.elapsedRealtimeNanos()
        if (receiverClock.update(time, estimate)) {
            hostClockOffsetNs = receiverClock.at(time)
            syncRttMs = delay
            lastSyncSampleMs = now
        }
        push()
    }

    private fun processAudio(from: Peer, data: ByteArray) {
        if (host || from.address != selectedHost || !from.verified.get()) return
        val a = MeshProtocol.parseAudio(data)
        if (a.hops != 0) return // Bluetooth Audio Share is strictly Host-direct.
        if(lastAudioOrigin!=a.origin) {
            val previousOrigin = lastAudioOrigin
            lastAudioOrigin=a.origin
            history.clear();audio.resetPlaybackStream()
            // Keep the decoder pre-probed for the first frame of a session;
            // recreate it only when an already-active Host stream changes.
            if (previousOrigin != null) opus.closeDecoder()
        }
        if (!history.firstTime(a.origin, a.sequence)) { duplicates.incrementAndGet(); return }
        received.incrementAndGet()
        // Direct-only Receiver: decode and play the Host frame; never forward it.
        val offset = receiverClock.at(SystemClock.elapsedRealtimeNanos())
        receivedDelayMs=a.playoutDelayMs
        if (offset == null) waitingForSync.incrementAndGet()
        else {
            val pcm=if(a.codec==1){
                val decoded = if(opus.startDecoder()) opus.decode(a.pcm) else null
                if (decoded == null) {
                    opusDecodeFailures.incrementAndGet()
                    val consecutive = opusDecodeConsecutiveFailures.incrementAndGet()
                    if (consecutive >= 5 && localOpusDecoderReady) {
                        localOpusDecoderReady = false
                        val capabilityToken = MeshProtocol.codecCapabilityPingToken(
                            SystemClock.elapsedRealtimeNanos(), false)
                        peers[from.address]?.enqueue(MeshProtocol.Packet(MeshProtocol.PING,
                            MeshProtocol.millisToken(capabilityToken)))
                        log("Opus decode repeatedly failed; requested safe PCM fallback")
                    }
                    null
                } else {
                    opusDecodeConsecutiveFailures.set(0)
                    decoded
                }
            } else {
                opusDecodeConsecutiveFailures.set(0)
                a.pcm
            }
            if(pcm!=null) audio.enqueue(a.sequence, pcm,
                ClockMath.receiverDeadline(a.capturedAtNs, a.playoutDelayMs, offset))
        }
    }

    private fun emitMicAudio(pcm: ByteArray,capturedNs:Long) = synchronized(sendEpochLock) {
        if (!running.get() || !host) return
        val group = peers.values.filter { it.verified.get() }
        if (group.isEmpty()) return
        val frame = sendEpoch.next(capturedNs) ?: return
        history.firstTime(frame.origin, frame.sequence)
        val useOpus = opusEnabled && BluetoothCodecPolicy.shouldUseOpus(
            group.size, localOpusEncoderReady, group.all { it.remoteOpusDecoderSupported })
        val encoded = if (useOpus) opus.encode(pcm) else null
        if (useOpus) {
            if (encoded == null) {
                opusEncodeFailures.incrementAndGet()
                if (opusEncodeConsecutiveFailures.incrementAndGet() >= 5) {
                    localOpusEncoderReady = false
                    updateBluetoothCodecMode("encoder output unavailable")
                }
            } else opusEncodeConsecutiveFailures.set(0)
        }
        // Capture and encode once; each Host-direct peer receives its own
        // adaptive playout target. No Bluetooth receiver-to-receiver forwarding.
        group.sortedBy { it.groupId }.forEach { peer ->
            val delay = peer.playoutDelayMs.coerceIn(AdaptivePlayoutPolicy.MIN_DELAY_MS,
                AdaptivePlayoutPolicy.MAX_DELAY_MS)
            peer.enqueueAudio(frame.origin, frame.sequence,
                if (audio.sourceKind == "internalMedia") capturedNs - delay * 1_000_000L else capturedNs,
                delay, pcm, encoded)
            sent.incrementAndGet()
        }
    }

    fun setMic(enabled: Boolean) {
        check(running.get() && host) { "Microphone only available to active host" }
        if (enabled) {
            WaveInternalMediaTap.detachSink(internalMediaSink)
            outgoingAudio.clear()
            audio.startCapture()
            setGlobalPlaybackState(true)
        } else {
            audio.stopCapture()
            setGlobalPlaybackState(false)
        }
        log(if (enabled) "Host microphone LIVE" else "Host microphone stopped")
        push()
    }

    fun setDeviceAudio(projection: MediaProjection) {
        check(running.get() && host) { "Start HOST session first" }
        WaveInternalMediaTap.detachSink(internalMediaSink);outgoingAudio.clear()
        audio.startDeviceAudio(projection)
        setGlobalPlaybackState(true)
        log("Device audio capture active — only capturable media will stream")
        push()
    }

    fun setTargetDelay(ms: Int) {
        require(ms in 160..600) { "Delay target must be 160..600 ms" }
        peers.values.filter { it.verified.get() }.forEach { it.playoutDelayMs = ms }
        log("Direct peer playout targets updated: ${ms}ms")
        push()
    }

    fun setFastMode(fast: Boolean) {
        audio.primeFrames = if (fast) 2 else 3
        push()
    }

    fun setPlayback(enabled: Boolean, volume: Double) {
        audio.volume = volume.toFloat()
        audio.playbackEnabled = enabled
        push()
    }

    private fun wifiRadioOn(): Boolean = try {
        val wifi=context.applicationContext.getSystemService(Context.WIFI_SERVICE) as? android.net.wifi.WifiManager
        wifi?.isWifiEnabled == true
    } catch (_:Exception) { false }
    fun state(): Map<String, Any?> {
        val peerStates = peers.values.map { p ->
            mapOf<String, Any?>(
                "address" to p.address, "verified" to p.verified.get(),"name" to p.remoteName,
                "gain" to desired[p.address]?.get("GAIN"),"role" to desired[p.address]?.get("ROLE"),
                "rfcommSlot" to (p.inboundSlot?.let { it + 1 } ?: 0),
                "groupId" to p.groupId,
                "playoutDelayMs" to p.playoutDelayMs,
                "clockSyncSeen" to p.clockSyncSeen,
                "rttMs" to p.rttMs, "pending" to p.pendingQueueSize(),
                "controlPending" to p.controlQueueSize(),
                "controlDrops" to p.controlDrops.get(),
                "audioDrops" to p.audioDrops.get(),
                "dropped" to p.dropped.get(), "remoteNodeId" to p.remoteNodeId,
                "opusDecoderSupported" to p.remoteOpusDecoderSupported,
                "writerPackets" to p.writerPackets.get(),
                "writerBytes" to p.writerBytes.get(),
                "writerSlowWrites" to p.writerSlowWrites.get(),
                "writerMaxDurationMs" to p.writerMaxDurationMs,
                "lastSuccessfulWriteAgeMs" to (if (p.lastSuccessfulWriteMs > 0L)
                    SystemClock.elapsedRealtime() - p.lastSuccessfulWriteMs else null),
                "ageMs" to (SystemClock.elapsedRealtime() - p.lastHeardMs)
            )
        }.sortedBy { it["address"].toString() }
        return mapOf(
            "running" to running.get(), "host" to host, "room" to room,
            "joined" to (host || (hostClockOffsetNs != null &&
                selectedHost?.let { peers[it]?.verified?.get() } == true)),
                "directOnly" to true,
            "directCapacity" to 4,
            "configuredCapacity" to capacity,
            "groupAReceivers" to peerStates.count { it["verified"] == true && it["groupId"] == "A" },
            "groupBReceivers" to peerStates.count { it["verified"] == true && it["groupId"] == "B" },
            "groupAssignments" to directGroups.snapshot(),
            "nodeId" to nodeId.toString(), "connected" to peerStates.count { it["verified"] == true },
            "peers" to peerStates.filter{it["verified"]==true},
            "pending" to peers.values.filter{host && it.helloReceived && !it.verified.get()}.map{mapOf("id" to it.address,"name" to it.remoteName,"ip" to it.address)}, "capturing" to audio.isCapturing,
            "captureSource" to audio.sourceKind,
            "estimatedOutputDeadlineErrorMs" to audio.outputErrorMs, "outputRouteType" to audio.outputRoute,
            "outputRouteChangeCount" to audio.routeChangeCount.get(),
            "firstAudioReceived" to audio.hasReceivedFirstAudio(),
            "firstAudioRecoveryAttempts" to audio.firstAudioRecoveryCount(),
            "arrivalJitterMs" to audio.jitterMs, "sequenceGaps" to audio.sequenceGaps.get(),
            "playoutQueueDepth" to audio.queueDepth,
            "receiverClock" to receiverClock.diagnostics(SystemClock.elapsedRealtimeNanos()),
            "senderQueue" to outgoingAudio.size,"senderDrops" to droppedSenderFrames.get(),
            "mediaPcmFrames" to WaveInternalMediaTap.frameCount(),
            "mediaTapQueueDepth" to WaveInternalMediaTap.pendingBufferCount(),
            "mediaTapInputDrops" to WaveInternalMediaTap.droppedInputBuffers(),
            "mediaTapStaleDrops" to WaveInternalMediaTap.staleInputBuffers(),
            "mediaTapProcessedBuffers" to WaveInternalMediaTap.processedInputBuffers(),
            "mediaTapPeakQueueDepth" to WaveInternalMediaTap.peakInputQueueDepth(),
            "mediaTapMaxQueueAgeMs" to WaveInternalMediaTap.maxInputQueueAgeMs(),
            "targetDelayMs" to (if (host) peers.values.filter { it.verified.get() }
                .maxOfOrNull { it.playoutDelayMs } ?: AdaptivePlayoutPolicy.INITIAL_DELAY_MS
                else receivedDelayMs),
            "decodedFrames" to audio.decodedFrames.get(),"parentAddress" to selectedHost,
            "opusEnabled" to opusEnabled,
            "bluetoothCodecMode" to if (opusEnabled) "OPUS" else "PCM",
            "localOpusEncoderReady" to localOpusEncoderReady,
            "localOpusDecoderReady" to localOpusDecoderReady,
            "opusEncodeFailures" to opusEncodeFailures.get(),
            "opusDecodeFailures" to opusDecodeFailures.get(),
            "opusEncoderBackend" to opus.encoderBackend,
            "opusDecoderBackend" to opus.decoderBackend,
            "clockSynced" to (host || hostClockOffsetNs != null),
            "clockRttMs" to syncRttMs, "clockOffsetMs" to ((hostClockOffsetNs ?: 0L) / 1_000_000.0),
            "unsyncedAudioFrames" to waitingForSync.get(), "lateAudioFrames" to audio.latePlayback.get(),
            "audioQueued" to audio.pendingFrames,
            "receiverQueueCapacityFrames" to audio.queueCapacityFrames,
            "primeFrames" to audio.primeFrames,
            "sent" to sent.get(), "received" to received.get(),
            "duplicates" to duplicates.get(),
            "linkDrops" to linkDrops.get(), "lastDisconnectReason" to lastDisconnectReason,
            "audioTrackWriteErrors" to audio.writeErrors.get(),
            "audioTrackPartialWrites" to audio.partialWrites.get(),
            "audioTrackLastWriteError" to audio.lastWriteError,
            "audioOutputEngine" to audio.outputEngineName,
            "audioTrackSampleRateHz" to audio.audioTrackSampleRateHz,
            "audioTrackBufferFrames" to audio.audioTrackBufferFrames,
            "audioTrackCapacityFrames" to audio.audioTrackCapacityFrames,
            "audioTrackBufferMs" to audio.audioTrackBufferMs,
            "audioTrackUnderruns" to audio.audioTrackUnderruns.get(),
            "lastAudioPacketAgeMs" to audio.receivedAudioAgeMs(SystemClock.elapsedRealtime()),
        "playbackRunning" to audio.isPlaybackRunning,
            "playbackRecoveryAttempts" to playbackRecoveryAttempts,
            "wifiRadioOn" to wifiRadioOn(),
            "audioDrops" to (audio.droppedPlayback.get()+audio.latePlayback.get()),
            "underruns" to audio.underruns.get(),
            "playbackEnabled" to audio.playbackEnabled,
            "hostPlaybackEnabled" to audio.hostPlaybackEnabled,
            "hostStreamPaused" to globalPlaybackPaused,
            "hostVolume" to audio.hostVolume.toDouble(), "volume" to audio.volume.toDouble(),
            "speakerRole" to speakerRole,
            "translationRevision" to (lastCaption?.sequence ?: 0L),
            "translationText" to (lastCaption?.text ?: ""),
            "translationLanguage" to (lastCaption?.language ?: ""),
            "logs" to synchronized(eventLock) { events.toList() }
        )
    }

    fun push() {
        val snapshot = state()
        main.post { callback(snapshot) }
    }

    private fun log(s: String) {
        synchronized(eventLock) {
            if (events.size >= 18) events.removeFirst()
            events.add("${SystemClock.elapsedRealtime() / 1000}s  $s")
        }
        push()
    }
}
