import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'smart_translation_relay.dart';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:wave_flutter/core/config/wave_supabase.dart';
import 'package:wave_flutter/features/translation/data/services/microphone_input.dart';
import 'package:wave_flutter/features/translation/data/services/voice_output.dart';
import 'package:wave_flutter/features/translation/domain/services/caption_speech_accumulator.dart';

/// Encrypted TLS to the authorized room-media gateway. This never captures
/// external apps, other phone audio, or user media files.
abstract final class GroupMediaConfiguration {
  // Existing deployments may still specify /v1/room-stream. For the new
  // simultaneous Gemini 3.5 S2S feature, always select the dedicated path.
  // The legacy silence-chunk path remains a labelled degraded fallback only.
  static const _configured = String.fromEnvironment('WAVE_ROOM_MEDIA_URL');
  // Public WSS endpoint from the user's Translation donor project.
  // Compile-time --dart-define can override it; credentials stay server-side.
  static const _live = String.fromEnvironment('WAVE_LIVE_ROOM_MEDIA_URL');
  static const _defaultLive =
      'wss://wave-live-translation-gateway.fastapicloud.dev/v1/room-live';
  static String get endpoint {
    // Explicit build settings take precedence over the donor's public default.
    final raw = _live.isNotEmpty
        ? _live
        : _configured.isNotEmpty ? _configured : _defaultLive;
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || !uri.hasAuthority) return '';
    // Support public HTTPS base URLs as secure WSS WebSocket endpoints.
    // Never upgrade insecure ws:// or http:// automatically.
    final secure = uri.scheme == 'https'
        ? uri.replace(scheme: 'wss') : uri;
    if (secure.scheme != 'wss') return '';
    if (secure.path.isEmpty || secure.path == '/') {
      return secure.replace(path: '/v1/room-live').toString();
    }
    if (secure.path.endsWith('/v1/room-stream')) {
      return secure.replace(path: '/v1/room-live').toString();
    }
    return secure.toString();
  }
  static bool get configured {
    final url = Uri.tryParse(endpoint);
    return url != null && url.scheme == 'wss' && url.hasAuthority;
  }
}

class GroupVoiceSegment {
  const GroupVoiceSegment({required this.sequence, required this.language,
    required this.caption, required this.bytes, required this.mime,
    required this.timestampMs, required this.passthrough,this.outgoing=false});
  final int sequence;
  final String language;
  final String caption;
  final Uint8List bytes;
  final String mime;
  final int timestampMs;
  final bool passthrough;
  final bool outgoing;
}

class GroupMediaController extends ChangeNotifier {
  static const MethodChannel _foreground = MethodChannel('wave.translation/foreground');
  GroupMediaController({required this.roomId, required this.role, this.allowLocalRelay = false})
      : _microphone = RecordMicrophoneInput() {
    _liveVoiceEvents = _liveVoice.liveVoiceEvents.listen((event) {
      if (event == LiveVoiceEvent.playbackFailed) {
        _activateCaptionFallback('native playback start');
      }
    });
  }
  final String roomId;
  final String role;
  final MicrophoneInput _microphone;
  final AudioPlayer _player = AudioPlayer();
  // Reuse the already-existing Translation PCM16 -> Android AudioTrack player.
  // No modifications to locked Audio Share Kotlin/codec/method-channel code.
  final DeviceTranslatedVoiceOutput _liveVoice = DeviceTranslatedVoiceOutput();
  late final StreamSubscription<LiveVoiceEvent> _liveVoiceEvents;
  final FlutterTts _captionTts = FlutterTts();
  final CaptionSpeechAccumulator _captionSpeech = CaptionSpeechAccumulator();
  Future<void> _liveFeed = Future<void>.value();
  Future<void> _captionSpeechTail = Future<void>.value();
  Timer? _captionSpeechTimer;
  Timer? _audioArrivalWatchdog;
  Timer? _firstAudioHealthWatchdog;
  Timer? _midStreamAudioWatchdog;
  DateTime? _lastLiveAudioAt;
  DateTime? _lastLiveCaptionAt;
  int _droppedStaleLiveFrames = 0;
  int _peakLiveQueueAgeMs = 0;
  final StringBuffer _pendingFallbackCaption = StringBuffer();
  String? _captionTtsLocale;
  bool _captionTtsReady = false;
  bool _captionTtsFallback = false;
  bool _liveAudioSeen = false;
  int _pcmGeneration = 0;

  void _resetPcm() {
    _pcmGeneration++;
    // Serialize native playback shutdown behind outstanding feed operations.
    // Prevent previous-language/previous-epoch bytes from playing on rejoin.
    _liveFeed = _liveFeed.then((_) => _liveVoice.stopLive())
        .catchError((Object _) {});
  }

  void _activateCaptionFallback(String stage) {
    if (_disposed || role != 'receiver' || !voiceEnabled || microphoneActive ||
        _captionTtsFallback) return;
    _captionTtsFallback = true;
    // Invalidate already-queued PCM packets and dispose the failed player after
    // the serialized feed completes. Future audio_delta packets are ignored;
    // caption_delta remains the one and only speech fallback source.
    _resetPcm();
    _captionSpeech.reset();
    final pending = _pendingFallbackCaption.toString().trim();
    _pendingFallbackCaption.clear();
    final snapshot = pending.isNotEmpty ? pending : liveCaption.trim();
    if (snapshot.isNotEmpty) {
      _captionSpeech.addSnapshot(snapshot);
      _scheduleCaptionTts();
    }
    message = 'Live voice playback failed during $stage; using this phone’s text-to-speech voice.';
    _notify();
  }
  String liveCaption = '';
  bool streamingAudio = false;
  String? _activeGroupEpoch;
  int _lastLiveSequence = 0;
  int livePacketGapCount = 0;
  String? _resumeEpoch;
  int _resumeSequence = 0;
  final Queue<GroupVoiceSegment> _speakerQueue = Queue<GroupVoiceSegment>();
  final List<GroupVoiceSegment> _history = [];
  List<GroupVoiceSegment> get history => List.unmodifiable(_history);
  WebSocketChannel? _websocket;
  StreamSubscription<dynamic>? _websocketSubscription;
  StreamSubscription<Uint8List>? _micSubscription;
  StreamSubscription<AuthState>? _authSubscription;
  bool _disposed = false;
  bool connected = false;
  bool roomEnded = false;
  bool hostOffline = false;
  bool microphoneActive = false;
  bool voiceEnabled = true;
  bool captionsEnabled = true;
  bool creditPaused = false;
  bool _playerBusy = false;
  Completer<void>? _playInterrupt;
  Future<void>? _connecting;
  Timer? _reconnectTimer;
  int _reconnectCount = 0;
  bool _blockedByServer = false;
  String mode = 'conversation';
  String source = 'ta';
  String target = 'en';
  String? message;
  String providerName = '';
  int _outgoingSequence = 0;
  int _lastIncomingSequence = 0;
  String? _streamId;

  String get connectionDiagnostic {
    if (_blockedByServer) return 'Authorization blocked · manual retry required';
    if (connected) {
      final provider = providerName.isEmpty ? 'provider pending' : providerName;
      final output = streamingAudio ? 'live PCM' : (role == 'receiver' ? 'captions + device voice' : 'captions only');
      return 'Gateway connected · $provider · $output';
    }
    if (_connecting != null) return 'Opening secure gateway connection';
    if (_reconnectCount > 0) return 'Gateway reconnect attempt $_reconnectCount';
    return GroupMediaConfiguration.configured
        ? 'Gateway disconnected'
        : 'Gateway URL missing';
  }

  void _interruptPlayback() {
    final signal = _playInterrupt;
    if (signal != null && !signal.isCompleted) signal.complete();
  }

  void _notify() {if (!_disposed) notifyListeners();}

  Future<void> connect() {
    if (_disposed || connected || _blockedByServer) return Future<void>.value();
    if (_connecting != null) return _connecting!;
    final attempt = _connectOnce();
    _connecting = attempt;
    return attempt.whenComplete(() { _connecting = null; });
  }

  Future<void> retryConnection() async {
    if (_disposed) return;
    _blockedByServer = false;
    await connect();
  }

  Future<void> _connectOnce() async {
    _reconnectTimer?.cancel();
    if (!GroupMediaConfiguration.configured) {
      throw StateError('WAVE_ROOM_MEDIA_URL (wss://) is not configured.');
    }
    final client = await WaveSupabase.client();
    final session = client.auth.currentSession;
    _authSubscription ??= client.auth.onAuthStateChange.listen((state) {
      if (state.event == AuthChangeEvent.signedOut) {
        _blockedByServer = true;
        message = 'Account signed out. Translation stopped.';
        unawaited(close());
      } else if (state.event == AuthChangeEvent.tokenRefreshed &&
          state.session != null && connected) {
        _websocket?.sink.add(jsonEncode({
          'type':'token_refresh','access_token':state.session!.accessToken,
        }));
      }
    });
    if (session == null || client.auth.currentUser?.isAnonymous == true) {
      throw StateError('Live Translation requires a signed-in account.');
    }
    await _websocketSubscription?.cancel();
    try { await _websocket?.sink.close(); } catch (_) {}
    final channel = WebSocketChannel.connect(Uri.parse(GroupMediaConfiguration.endpoint));
    _websocket = channel;
    try {
      await channel.ready.timeout(const Duration(seconds: 12));
    } catch (_) {
      if (identical(_websocket, channel)) _websocket = null;
      try { await channel.sink.close(); } catch (_) {}
      rethrow;
    }
    if (_disposed || !identical(_websocket,channel)) {
      await channel.sink.close();
      return;
    }
    _websocketSubscription = channel.stream.listen(
      _receive,
      onError: (Object _) {if (identical(_websocket,channel)) _connectionLost();},
      onDone: () {if (identical(_websocket,channel)) _connectionLost();},
      cancelOnError: false,
    );
    channel.sink.add(jsonEncode({
      'type':'join', 'room_id':roomId, 'role':role,
      'access_token':session.accessToken,
    }));
    _notify();
  }

  void _connectionLost() {
    if (_disposed) return;
    connected = false;
    _interruptPlayback();
    _speakerQueue.clear();
    _resetPcm();
    _firstAudioHealthWatchdog?.cancel();
    _firstAudioHealthWatchdog = null;
    _midStreamAudioWatchdog?.cancel();
    _midStreamAudioWatchdog = null;
    _lastLiveAudioAt = null;
    _lastLiveCaptionAt = null;
    liveCaption = '';
    _resumeEpoch = _activeGroupEpoch;
    _resumeSequence = _lastLiveSequence;
    _activeGroupEpoch = null;
    _lastLiveSequence = 0;
    unawaited(_player.stop());
    unawaited(stopMic());
    if (_blockedByServer) {
      _notify();
      return;
    }
    message = 'Reconnecting secure translation room…';
    _notify();
    _reconnectTimer?.cancel();
    final delays = <int>[2,4,8,16,30];
    final seconds = delays[_reconnectCount.clamp(0,4)];
    _reconnectCount++;
    _reconnectTimer = Timer(Duration(seconds:seconds), () async {
      if (_disposed || _blockedByServer) return;
      try {await connect();} catch (_) {_connectionLost();}
    });
  }

  void _receive(dynamic raw, {bool relayed = false}) {
    if (_disposed || raw is! String || raw.length > 4_000_000) return;
    try {
      final packet = jsonDecode(raw);
      if (packet is! Map<String,dynamic>) return;
      final type = packet['type'];
      if (relayed && type != 'caption_delta' && type != 'caption_end' && type != 'audio_delta') return;
      if (type == 'relay_lease') {
        if (!_relayNegotiated || _heldForCall || packet['stream_id'] != _streamId ||
            packet['language'] != target) return;
        final slot = packet['slot'];
        final key = packet['key'];
        final duration = packet['expires_in_ms'];
        final serverTime = packet['server_time_ms'];
        if (slot is int && key is String && duration is int && serverTime is int) {
          _relay.grant(slot, key, duration, serverTime);
        }
        return;
      }
      if (type == 'room_ended') {
        roomEnded = true;
        connected = false;
        hostOffline = false;
        _blockedByServer = true;
        message = 'The Host ended this session.';
        _stopRelay();
        _reconnectTimer?.cancel();
        _speakerQueue.clear();
        _interruptPlayback();
        _resetPcm();
        unawaited(stopMic());
        unawaited(_player.stop());
        _notify();
        return;
      } else if (type == 'host_offline') {
        hostOffline = true;
        message = 'Host temporarily disconnected. Waiting up to ${packet['rejoin_window_seconds'] ?? 30} seconds for the Host to return.';
        _stopRelay();
        _speakerQueue.clear();
        _firstAudioHealthWatchdog?.cancel();
        _firstAudioHealthWatchdog = null;
        _midStreamAudioWatchdog?.cancel();
        _midStreamAudioWatchdog = null;
        _liveAudioSeen = false;
        _lastLiveAudioAt = null;
        _lastLiveCaptionAt = null;
        _pendingFallbackCaption.clear();
        _interruptPlayback();
        _resetPcm();
        unawaited(_player.stop());
        _notify();
        return;
      } else if (type == 'host_resumed') {
        hostOffline = false;
        message = null;
        _notify();
        return;
      } else if (type == 'ready') {
        // Every fresh server stream starts sequence at one. Reset stale
        // client sequence/playback state even after a dropped connection.
        final nextStream = packet['stream_id']?.toString();
        if (_streamId != nextStream) {
          _delivery.reset();
          _relay.clearLease();
        }
        _streamId = nextStream;
        providerName = packet['provider']?.toString() ?? '';
        streamingAudio = packet['streaming_audio'] == true;
        _liveAudioSeen = false;
        _lastLiveAudioAt = null;
        _lastLiveCaptionAt = null;
        _pendingFallbackCaption.clear();
        _captionTtsFallback = role == 'receiver' && !streamingAudio;
        _firstAudioHealthWatchdog?.cancel();
        if (role == 'receiver' && voiceEnabled && streamingAudio) {
          _firstAudioHealthWatchdog = Timer(const Duration(seconds: 5), () {
            _firstAudioHealthWatchdog = null;
            if (!_disposed && connected && !_liveAudioSeen && voiceEnabled) {
              message = 'Connected, but translated voice has not arrived yet. Check the Host microphone and network.';
              _notify();
            }
          });
        }
        _audioArrivalWatchdog?.cancel();
        _midStreamAudioWatchdog?.cancel();
        _midStreamAudioWatchdog = null;
        _lastLiveAudioAt = null;
        _lastLiveCaptionAt = null;
        _pendingFallbackCaption.clear();
        _droppedStaleLiveFrames = 0;
        _peakLiveQueueAgeMs = 0;
        _captionSpeechTimer?.cancel();
        _captionSpeech.reset();
        _pendingFallbackCaption.clear();
        _captionTtsReady = false;
        _captionTtsLocale = null;
        unawaited(_captionTts.stop());
        liveCaption = '';
        _activeGroupEpoch = null;
        _lastLiveSequence = 0;
        livePacketGapCount = 0;
        _resetPcm();
        _lastIncomingSequence = 0;
        _outgoingSequence = 0;
        _speakerQueue.clear();
        _interruptPlayback();
        unawaited(_player.stop());
        mode = packet['mode']?.toString() ?? 'conversation';
        source = packet['source']?.toString() ?? 'ta';
        target = packet['target']?.toString() ?? 'en';
        if (role == 'receiver' && voiceEnabled) {
          // Warm the local fallback voice while the provider's PCM path starts.
          unawaited(_prepareCaptionTts());
        }
        connected = true;
        roomEnded = false;
        hostOffline = false;
        if (allowLocalRelay && role == 'receiver' && mode == 'broadcast' &&
            packet['relay_protocol'] == 1) {
          _relayNegotiated = true;
          _relayPulse ??= Timer.periodic(const Duration(seconds: 6), (_) {
            unawaited(_refreshRelay());
          });
          unawaited(_refreshRelay());
        } else {
          _stopRelay();
        }
        if (_resumeEpoch != null && _resumeSequence >= 0) {
          _websocket?.sink.add(jsonEncode({
            'type':'resume', 'stream_epoch':_resumeEpoch,
            'last_ack':_resumeSequence,
          }));
        }
        _reconnectCount = 0;
        _reconnectTimer?.cancel();
        message = null;
      } else if (type == 'credit_paused') {
        _relay.clearLease();
        creditPaused = true;
        message = 'Translation paused: credits unavailable. Room stays open.';
        unawaited(stopMic());
        _resetPcm();
      } else if (type == 'credit_available') {
        creditPaused = false;
        message = null;
      } else if (type == 'media_paused') {
        final reason = packet['reason']?.toString();
        if (reason == 'target_language_not_supported') {
          message = 'The configured live provider cannot output this language.';
        } else if (reason == 'translation_reconnecting') {
          final retry = (packet['retry_after_seconds'] as num?)?.toInt();
          message = 'Translation reconnecting${retry == null ? '' : ' in about ${retry}s'}. Room stays connected.';
        } else {
          message = 'Translation service unavailable. Room stays connected.';
        }
      } else if (type == 'language') {
        _relay.clearLease();
        _delivery.reset();
        _speakerQueue.clear();
        _interruptPlayback();
        unawaited(_player.stop());
        _captionSpeechTimer?.cancel();
        _audioArrivalWatchdog?.cancel();
        _firstAudioHealthWatchdog?.cancel();
        _midStreamAudioWatchdog?.cancel();
        _midStreamAudioWatchdog = null;
        _captionSpeech.reset();
        _pendingFallbackCaption.clear();
        _captionTtsReady = false;
        _captionTtsLocale = null;
        _liveAudioSeen = false;
        _lastLiveAudioAt = null;
        _lastLiveCaptionAt = null;
        _pendingFallbackCaption.clear();
        _captionTtsFallback = role == 'receiver' && !streamingAudio;
        unawaited(_captionTts.stop());
        _resetPcm();
        liveCaption = '';
        _activeGroupEpoch = null;
        _lastLiveSequence = 0;
        target = packet['target']?.toString() ?? target;
        if (role == 'receiver' && voiceEnabled) {
          unawaited(_prepareCaptionTts());
        }
        _lastIncomingSequence = 0;
      } else if (type == 'replay_unavailable') {
        _activeGroupEpoch = null;
        _lastLiveSequence = 0;
        _resetPcm();
      } else if (type == 'error') {
        _stopRelay();
        _blockedByServer = true;
        connected = false;
        _reconnectTimer?.cancel();
        _speakerQueue.clear();
        _interruptPlayback();
        unawaited(_player.stop());
        _resetPcm();
        liveCaption = '';
        providerName = '';
        unawaited(stopMic());
        message = packet['message']?.toString() ?? 'Translation unavailable.';
      } else if (type == 'caption_delta' || type == 'caption_end' || type == 'audio_delta') {
        if (_heldForCall) return;
        // Delta-based live output. No waiting for MIC OFF or complete MP3.
        // Audio and captions are tagged to the same provider stream epoch.
        final epoch = packet['stream_epoch']?.toString();
        final incomingStream = packet['stream_id']?.toString();
        final language = packet['language']?.toString();
        final intended = role == 'host' ? source : target;
        if (_streamId != null && incomingStream != _streamId) return;
        if (epoch == null || epoch.isEmpty || language == null || language != intended) return;
        final sequence = (packet['sequence'] as num?)?.toInt() ?? -1;
        if (!_delivery.accept(epoch, sequence, relayed: relayed)) return;
        if (relayed) {
          message = 'Using nearby relay. Checking direct cloud…';
        } else {
          if (!_delivery.usingRelay && message?.startsWith('Using nearby relay') == true) {
            message = null;
          }
          if (_relayNegotiated) _relay.forwardCloud(packet);
        }
        if (_activeGroupEpoch != epoch) {
          _captionSpeechTimer?.cancel();
          _captionSpeech.reset();
          if (streamingAudio && _captionTtsFallback) {
            _captionTtsFallback = false;
            _liveAudioSeen = false;
            unawaited(_captionTts.stop());
          }
          _activeGroupEpoch = epoch;
          _lastLiveSequence = 0;
          liveCaption = '';
          _resetPcm();
        }
        if (sequence <= _lastLiveSequence) return;
        if (_lastLiveSequence > 0 && sequence > _lastLiveSequence + 1) {
          // Real-time audio must stay live. Replaying old PCM after a transient
          // packet gap creates audible delayed speech and a growing backlog.
          // Count the gap, advance to the newest packet, and continue playback.
          livePacketGapCount += sequence - _lastLiveSequence - 1;
        }
        _lastLiveSequence = sequence;
        if (!relayed && connected) {
          _websocket?.sink.add(jsonEncode({
            'type':'media_ack','stream_epoch':epoch,'last_ack':sequence,
          }));
        }
        if (type == 'caption_delta') {
          final delta = packet['delta'];
          if (delta is String && delta.isNotEmpty && delta.length <= 2000) {
            liveCaption = liveCaption + delta;
            _lastLiveCaptionAt = DateTime.now();
            if (role == 'receiver' && voiceEnabled && !microphoneActive) {
              if (!streamingAudio || _captionTtsFallback) {
                _captionSpeech.addDelta(delta);
                _scheduleCaptionTts();
              } else if (_liveAudioSeen) {
                // Keep only captions newer than the last successful PCM frame
                // so a mid-stream fallback never repeats already-heard text.
                _pendingFallbackCaption.write(delta);
              } else {
                _pendingFallbackCaption.write(delta);
                _scheduleAudioArrivalFallback();
              }
            }
            if (_liveAudioSeen) _armMidStreamAudioWatchdog();
          }
        } else if (type == 'caption_end') {
          final complete = liveCaption.trim();
          if (complete.isNotEmpty) {
            _history.add(GroupVoiceSegment(
              sequence: sequence,
              language: language,
              caption: complete,
              bytes: Uint8List(0), mime: '',
              timestampMs: DateTime.now().millisecondsSinceEpoch,
              passthrough: false, outgoing: role == 'host',
            ));
            liveCaption = '';
          }
        } else {
          final firstAudioFrame = !_liveAudioSeen;
          _liveAudioSeen = true;
          _lastLiveAudioAt = DateTime.now();
          if (message?.startsWith('Connected, but translated voice has not arrived yet') == true) {
            message = null;
          }
          _audioArrivalWatchdog?.cancel();
          _firstAudioHealthWatchdog?.cancel();
          _firstAudioHealthWatchdog = null;
          if (firstAudioFrame) _captionSpeech.reset();
          _pendingFallbackCaption.clear();
          _armMidStreamAudioWatchdog();
          // Once the captions-only fallback has started, keep one output path
          // for the rest of this stream; do not switch mid-utterance and replay
          // the same translation twice if delayed PCM eventually appears.
          if (_captionTtsFallback) return;
          final rawPcm = packet['pcm16_base64'];
          if (packet['sample_rate_hz'] != 24000 ||
              rawPcm is! String || rawPcm.length > 260000) return;
          final data = base64Decode(rawPcm);
          if (data.isEmpty || data.length.isOdd || data.length > 192000) return;
          if (voiceEnabled && !microphoneActive) {
            // The serial native feed is bounded to 320 ms. A frame that waits
            // too long is stale speech: explicitly switch this receiver to its
            // local caption-TTS fallback instead of silently dropping it.
            if (_pendingLiveFrames >= 8) {
              _activateCaptionFallback('live PCM backlog exceeded 320 ms');
              return;
            }
            _pendingLiveFrames++;
            final generation = _pcmGeneration;
            final queuedAt = DateTime.now();
            _liveFeed = _liveFeed.then((_) async {
              final ageMs = DateTime.now().difference(queuedAt).inMilliseconds;
              if (ageMs > _peakLiveQueueAgeMs) _peakLiveQueueAgeMs = ageMs;
              if (generation != _pcmGeneration || _disposed ||
                  (!connected && !_relay.available) || !voiceEnabled || microphoneActive) return;
              if (ageMs > 280) {
                _droppedStaleLiveFrames++;
                _activateCaptionFallback('stale live PCM frame exceeded 280 ms');
                return;
              }
              await _liveVoice.pushLive(data);
            }).catchError((Object error) async {
              if (_disposed || _captionTtsFallback || generation != _pcmGeneration) return;
              // One bounded player recreation/re-feed attempt. Never loop
              // indefinitely or replay an unbounded backlog after failure.
              try {
                await _liveVoice.stopLive();
                await Future<void>.delayed(const Duration(milliseconds: 100));
                final ageMs = DateTime.now().difference(queuedAt).inMilliseconds;
                if (_disposed || generation != _pcmGeneration || (!connected && !_relay.available) ||
                    !voiceEnabled || microphoneActive || _captionTtsFallback || ageMs > 280) {
                  _droppedStaleLiveFrames++;
                  _activateCaptionFallback('PCM recovery exceeded live latency budget');
                  return;
                }
                await _liveVoice.pushLive(data);
              } on Object catch (retryError) {
                final stage = retryError is LivePcmPlaybackFailure
                    ? retryError.stage.name : 'native PCM playback';
                _activateCaptionFallback(stage);
              }
            }).whenComplete(() => _pendingLiveFrames--);
          }
        }
      } else if (type == 'source_caption') {
        final text = packet['caption']?.toString() ?? '';
        if (text.isNotEmpty) {
          _history.add(GroupVoiceSegment(
            sequence:(packet['sequence'] as num?)?.toInt() ?? -1,
            language:packet['language']?.toString()??source,
            caption:text,bytes:Uint8List(0),mime:'',
            timestampMs:(packet['received_at_ms'] as num?)?.toInt()??0,
            passthrough:true,outgoing:true,
          ));
        }
      } else if (type == 'segment') {
        final sequence = (packet['sequence'] as num?)?.toInt() ?? -1;
        final language = packet['language']?.toString() ?? '';
        // Ignore stale/cross-language frames, including old WebSocket epochs.
        final intended = role == 'host' ? source : target;
        final incomingStream=packet['stream_id']?.toString();
        if (_streamId != null && incomingStream != _streamId) return;
        if (sequence <= _lastIncomingSequence || language != intended) return;
        final data = packet['audio_base64'];
        if (data is! String || data.length > 3_000_000) return;
        final audio = base64Decode(data);
        if (audio.isEmpty || audio.length > 1_500_000) return;
        final mime = packet['audio_mime_type']?.toString() ?? '';
        if (mime != 'audio/mpeg' && mime != 'audio/wav') return;
        _lastIncomingSequence = sequence;
        final segment = GroupVoiceSegment(
          sequence:sequence, language:language,
          caption:packet['caption']?.toString() ?? '', bytes:audio,
          mime:mime,
          timestampMs:(packet['received_at_ms'] as num?)?.toInt() ?? 0,
          passthrough:packet['source_passthrough'] == true,
        );
        _history.add(segment);
        if (voiceEnabled) {
          _speakerQueue.add(segment);
          // Bounded queue prevents several minutes of accumulated speech.
          while (_speakerQueue.length > 4) _speakerQueue.removeFirst();
          unawaited(_playQueued());
        }
      }
      _notify();
    } on Object {
      // Fail closed on malformed or unsupported provider packets.
    }
  }

  String _captionLocale(String code) => switch (code) {
    'ta' => 'ta-IN',
    'en' => 'en-US',
    'si' => 'si-LK',
    _ => 'en-US',
  };

  void _armMidStreamAudioWatchdog() {
    if (role != 'receiver' || !streamingAudio || !_liveAudioSeen ||
        _captionTtsFallback || _disposed || !voiceEnabled || microphoneActive) return;
    _midStreamAudioWatchdog ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed || !connected || !voiceEnabled || microphoneActive || _captionTtsFallback) {
        _midStreamAudioWatchdog?.cancel();
        _midStreamAudioWatchdog = null;
        return;
      }
      final lastAudio = _lastLiveAudioAt;
      final lastCaption = _lastLiveCaptionAt;
      if (lastAudio == null || lastCaption == null) return;
      final audioAge = DateTime.now().difference(lastAudio);
      final captionAge = DateTime.now().difference(lastCaption);
      // Trigger only when translated captions are still arriving but the PCM
      // stream has starved; ordinary pauses in speech do not trigger fallback.
      if (audioAge >= const Duration(seconds: 3) &&
          captionAge <= const Duration(seconds: 2)) {
        _midStreamAudioWatchdog?.cancel();
        _midStreamAudioWatchdog = null;
        _activateCaptionFallback('mid-stream translated PCM starvation');
      }
    });
  }

  void _scheduleAudioArrivalFallback() {
    if (role != 'receiver' || !streamingAudio || _liveAudioSeen ||
        _captionTtsFallback || _audioArrivalWatchdog != null) return;
    _audioArrivalWatchdog = Timer(const Duration(milliseconds: 1500), () {
      _audioArrivalWatchdog = null;
      if (_disposed || !connected || _liveAudioSeen || !voiceEnabled ||
          microphoneActive || liveCaption.trim().isEmpty) return;
      // Some provider deployments announce an audio stream but only deliver
      // caption deltas. Fall back to receiver-local TTS instead of silent text.
      _captionTtsFallback = true;
      streamingAudio = false;
      _captionSpeech.reset();
      _captionSpeech.addSnapshot(liveCaption);
      message = 'Live translated audio did not arrive; using this phone’s text-to-speech voice.';
      _scheduleCaptionTts();
      _notify();
    });
  }

  void _scheduleCaptionTts() {
    _captionSpeechTimer?.cancel();
    _captionSpeechTimer = Timer(const Duration(milliseconds: 250), () {
      unawaited(_flushCaptionTts());
    });
  }

  Future<bool> _prepareCaptionTts() async {
    final locale = _captionLocale(target);
    if (_captionTtsReady && _captionTtsLocale == locale) return true;
    try {
      final dynamic available = await _captionTts.isLanguageAvailable(locale);
      if (available != true && available != 1) {
        throw StateError('No installed Android voice for $locale');
      }
      await _captionTts.setLanguage(locale);
      await _captionTts.setSpeechRate(.48);
      await _captionTts.awaitSpeakCompletion(true);
      _captionTtsReady = true;
      _captionTtsLocale = locale;
      return true;
    } catch (_) {
      _captionTtsReady = false;
      _captionTtsLocale = null;
      message = 'No Android text-to-speech voice is installed for ${target.toUpperCase()}. Install the language voice data in Android Text-to-speech settings.';
      _notify();
      return false;
    }
  }

  Future<void> _flushCaptionTts() async {
    _captionSpeechTimer?.cancel();
    _captionSpeechTimer = null;
    final text = _captionSpeech.takePending();
    if (text.isEmpty || _disposed || !voiceEnabled || microphoneActive || role != 'receiver') return;
    _captionSpeechTail = _captionSpeechTail.then((_) async {
      if (_disposed || _heldForCall || !voiceEnabled || microphoneActive || !_captionTtsFallback) return;
      if (!await _prepareCaptionTts()) return;
      try {
        await _captionTts.speak(text);
      } catch (_) {
        message = 'Translated caption voice could not play on this phone.';
        _notify();
      }
    });
    await _captionSpeechTail;
  }

  Future<void> _playQueued() async {
    if (_heldForCall) return;
    if (_playerBusy || microphoneActive || _disposed || !voiceEnabled) return;
    _playerBusy = true;
    try {
      await _player.setAudioContext(AudioContext(
        android: const AudioContextAndroid(
          isSpeakerphoneOn:true,
          audioMode:AndroidAudioMode.normal,
          usageType:AndroidUsageType.media,
          contentType:AndroidContentType.speech,
          audioFocus:AndroidAudioFocus.gain,
        ),
      ));
      while (_speakerQueue.isNotEmpty && !_disposed && !microphoneActive && voiceEnabled) {
        final packet = _speakerQueue.removeFirst();
        final completed = Completer<void>();
        final interrupted = Completer<void>();
        _playInterrupt = interrupted;
        final completion = _player.onPlayerComplete.listen((_) {
          if (!completed.isCompleted) completed.complete();
        });
        try {
          await _player.play(BytesSource(packet.bytes));
          await Future.any<void>([completed.future, interrupted.future])
              .timeout(const Duration(seconds: 35), onTimeout: () {});
        } finally {
          await completion.cancel();
          if (identical(_playInterrupt, interrupted)) _playInterrupt = null;
        }
      }
    } catch (_) {
      message = 'Device voice playback unavailable. Captions remain visible.';
      _notify();
    } finally {
      _playerBusy = false;
    }
  }

  final bool allowLocalRelay;
  static const _relayNetwork = MethodChannel('wave.native/commands');
  final _delivery = TranslationDelivery();
  Timer? _relayPulse;
  bool _relayNegotiated = false;
  late final _relay = SmartTranslationRelay(
    wantsRelay: () => !_heldForCall && !_blockedByServer && _delivery.needsRelay,
    onFrame: (packet) => _receive(jsonEncode(packet), relayed: true),
  );

  Future<void> _refreshRelay() async {
    if (_disposed || !_relayNegotiated) return;
    try {
      final network = await _relayNetwork.invokeMapMethod<String, dynamic>(
        'translationRelayNetwork',
      );
      if (_disposed || !_relayNegotiated) return;
      if (network == null) {
        _relay.close();
        if (!connected) {
          message = 'Reconnecting cloud. No local Wi-Fi or hotspot link.';
          _notify();
        }
        return;
      }
      if (!connected && !_relay.available) {
        message = 'Reconnecting cloud. No authorized nearby relay is available.';
        _notify();
      }
      final address = network['address'];
      final broadcast = network['broadcast'];
      final prefix = network['prefix'];
      if (address is String && broadcast is String && prefix is int) {
        await _relay.start(address, broadcast, prefix);
        if (connected && !_heldForCall && _relayNegotiated) {
          _websocket?.sink.add(jsonEncode({'type': 'relay_lease'}));
        }
      }
    } catch (_) {
      // Relay cannot turn on a radio or bypass an unavailable local network.
    }
  }

  void _stopRelay() {
    _relayPulse?.cancel();
    _relayNegotiated = false;
    _relay.close();
  }

  bool _heldForCall = false;
  int _pendingLiveFrames = 0;
  Future<void>? _startingMic;

  Future<void> holdForCall() async {
    _heldForCall = true;
    _relay.clearLease();
    try { await _startingMic; } catch (_) {}
    await stopMic();
    _speakerQueue.clear();
    _interruptPlayback();
    _captionSpeechTimer?.cancel();
    _captionSpeech.reset();
    _resetPcm();
    await _liveFeed;
    await _captionTts.stop();
    await _player.stop();
    await _liveVoice.stopLive();
  }

  void resumeAfterCall() {
    _heldForCall = false;
    liveCaption = '';
    _notify();
  }

  Future<void> startMic() async {
    if (_heldForCall || _startingMic != null) return;
    final start = _startMic();
    _startingMic = start;
    try { await start; } finally { _startingMic = null; }
  }

  Future<void> _startMic() async {
    if (!connected || microphoneActive || creditPaused) {
      throw StateError('Translation is not ready for microphone audio.');
    }
    if (role == 'receiver' && mode == 'broadcast') {
      throw StateError('Receiver microphone is OFF in Broadcast Mode.');
    }
    if (!await _microphone.requestPermission()) {
      throw StateError('Microphone permission is required.');
    }
    _speakerQueue.clear();
    _captionSpeechTimer?.cancel();
    _captionSpeech.clearPending();
    await _captionTts.stop();
    _interruptPlayback();
    await _player.stop();
    await _liveVoice.stopLive(); // avoid looping speaker voice into the mic
    if (_heldForCall) return;
    await _foreground.invokeMethod<void>('setMicActive', {'enabled': true});
    microphoneActive = true;
    _notify();
    try {
      _websocket?.sink.add(jsonEncode({'type':'mic_start'}));
      final stream = await _microphone.startPcm16();
      _micSubscription = stream.listen((pcm) {
        if (_heldForCall || !microphoneActive || !connected || pcm.isEmpty) return;
        _websocket?.sink.add(jsonEncode({
          'type':'audio','source_mode':'MIC',
          'sequence':++_outgoingSequence,'pcm16_base64':base64Encode(pcm),
        }));
      }, onError:(Object _) {
        message = 'Microphone capture failed. Check Android permissions.';
        unawaited(stopMic());
        _notify();
      });
    } catch (_) {
      microphoneActive = false;
      try { await _foreground.invokeMethod<void>('setMicActive', {'enabled': false}); } catch (_) {}
      _notify();
      rethrow;
    }
  }

  Future<void> stopMic() async {
    if (!microphoneActive && _micSubscription == null) return;
    microphoneActive = false;
    final subscription = _micSubscription;
    _micSubscription = null;
    await subscription?.cancel();
    await _microphone.stop();
    try { await _foreground.invokeMethod<void>('setMicActive', {'enabled': false}); } catch (_) {}
    try {
      _websocket?.sink.add(jsonEncode({'type':'mic_stop'}));
    } catch (_) { /* socket has already closed */ }
    _notify();
    if (!_heldForCall && role == 'receiver' && voiceEnabled && _captionTtsFallback && liveCaption.isNotEmpty) {
      _captionSpeech.reset();
      _captionSpeech.addSnapshot(liveCaption);
      _scheduleCaptionTts();
    }
    unawaited(_playQueued());
  }

  void checkCreditResume() {
    if (role == 'host' && connected) {
      _websocket?.sink.add(jsonEncode({'type':'credit_resume'}));
    }
  }

  Future<void> refreshLanguage(String expected) async {
    _relay.clearLease();
    _delivery.reset();
    target = expected;
    _lastIncomingSequence = 0;
    _speakerQueue.clear();
    _captionSpeechTimer?.cancel();
    _audioArrivalWatchdog?.cancel();
    _firstAudioHealthWatchdog?.cancel();
    _midStreamAudioWatchdog?.cancel();
    _midStreamAudioWatchdog = null;
    _captionSpeech.reset();
    _captionTtsReady = false;
    _captionTtsLocale = null;
    await _captionTts.stop();
    _interruptPlayback();
    await _player.stop();
    await _liveVoice.stopLive();
    liveCaption = '';
    _activeGroupEpoch = null;
    _lastLiveSequence = 0;
    _websocket?.sink.add(jsonEncode({'type':'language'}));
  }

  Future<void> setVoiceEnabled(bool yes) async {
    voiceEnabled = yes;
    if (!yes) {
      _speakerQueue.clear();
      _captionSpeechTimer?.cancel();
      _captionSpeech.reset();
      await _captionTts.stop();
      _interruptPlayback();
      await _player.stop();
      await _liveVoice.stopLive();
    } else if (role == 'receiver' &&
        (_captionTtsFallback || !streamingAudio) && liveCaption.isNotEmpty) {
      _captionTtsFallback = true;
      _captionSpeech.reset();
      _captionSpeech.addSnapshot(liveCaption);
      _scheduleCaptionTts();
    }
    _notify();
  }

  Future<void> close() async {
    if (_disposed) return;
    _disposed = true;
    _stopRelay();
    _interruptPlayback();
    _reconnectTimer?.cancel();
    _captionSpeechTimer?.cancel();
    _audioArrivalWatchdog?.cancel();
    _firstAudioHealthWatchdog?.cancel();
    _midStreamAudioWatchdog?.cancel();
    await _authSubscription?.cancel();
    await _liveVoiceEvents.cancel();
    try { await stopMic(); } catch (_) {}
    try {_websocket?.sink.add(jsonEncode({'type':'stop'}));}catch (_){}
    await _websocketSubscription?.cancel();
    await _websocket?.sink.close();
    await _player.dispose();
    await _captionTts.stop();
    _resetPcm();
    await _liveFeed;
    await _liveVoice.dispose();
    await _microphone.dispose();
    _speakerQueue.clear();
    super.dispose();
  }
}
