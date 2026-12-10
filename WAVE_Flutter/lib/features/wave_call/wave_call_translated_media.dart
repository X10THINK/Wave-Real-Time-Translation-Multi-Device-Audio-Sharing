import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:wave_flutter/core/config/wave_supabase.dart';
import 'package:wave_flutter/features/translation/data/services/microphone_input.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'call_pcm_buffer.dart';
import '../translation/domain/services/caption_speech_accumulator.dart';
import 'call_translated_audio_output.dart';

/// Independent translated-call media; never exposes untranslated voice
/// to the recipient or touches the Audio Share native engine.
/// WSS transport is encrypted, but provider access means NOT strict E2EE.
class WaveCallTranslatedMedia {
  WaveCallTranslatedMedia({
    required this.callId,
    required this.onStatus,
    required this.onMinutes,
    required this.onEnded,
    required this.onCaption,
    required this.onCaptionComplete,
  });

  final String callId;
  final void Function(String) onStatus;
  final void Function(int) onMinutes;
  final void Function(String) onEnded;
  final void Function(String) onCaption;
  final VoidCallback onCaptionComplete;

  static const _mediaUrl = String.fromEnvironment(
    'WAVE_CALL_TRANSLATE_URL',
    defaultValue: 'wss://wave-calling-gateway.fastapicloud.dev/v1/call-translate',
  );
  static bool get configured {
    final uri = Uri.tryParse(_mediaUrl);
    return uri != null && uri.scheme == 'wss' &&
        uri.hasAuthority && uri.userInfo.isEmpty;
  }

  final RecordMicrophoneInput _microphone = RecordMicrophoneInput();
  late final CallTranslatedAudioOutput _speaker =
      CallTranslatedAudioOutput(onEvent: _onNativeAudioEvent);
  late final DurationLimitedPcmQueue _voiceQueue = DurationLimitedPcmQueue(
    consume: _speaker.pushLive,
    sampleRateHz: 24000,
    maxPendingMs: 320,
    lowWaterMs: 120,
    onLowWater: _onVoiceQueueLowWater,
    onError: (Object _) {
      if (!_closed) _activateCaptionTtsFallback('translated call PCM queue/player failure');
    },
  );
  final Pcm16FrameAccumulator _micFrames = Pcm16FrameAccumulator(frameBytes: 640);
  final FlutterTts _captionTts = FlutterTts();
  final CaptionSpeechAccumulator _captionSpeech = CaptionSpeechAccumulator();
  Future<void> _captionSpeechTail = Future<void>.value();
  Timer? _firstAudioWatchdog;
  Timer? _connectionAudioHealthTimer;
  Timer? _midStreamAudioWatchdog;
  DateTime? _lastAudioAt;
  DateTime? _lastCaptionAt;
  String _captionLanguage = 'en';
  bool _firstAudioSeen = false;
  bool _captionTtsFallback = false;
  bool _captionTtsReady = false;
  bool _audioHealthDegraded = false;
  final StringBuffer _pendingFallbackCaption = StringBuffer();
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _socketSub;
  StreamSubscription<Uint8List>? _micSub;
  Uint8List? _deferredPcm;
  bool _closed = false;
  bool _mediaReady = false;
  bool _muted = false;
  bool _speakerphone = true;
  int _micSequence = 0;
  int? _lastOutputSequence;
  int _outputSequenceGaps = 0;
  int _clientMicFrames = 0;
  bool get muted => _muted;
  bool get speakerOn => _speakerphone;

  Future<void> open() async {
    if (_closed) throw StateError('Call is already closed.');
    if (!configured) {
      throw StateError(
        'WAVE_CALL_TRANSLATE_URL is missing. Deploy the separate '
        'WAVE Calls FastAPI gateway before enabling translated calls.');
    }
    if (!await _microphone.requestPermission()) {
      throw StateError('Microphone permission required for translated calls.');
    }
    try {
      final client = await WaveSupabase.client();
      final session = client.auth.currentSession;
      if (session == null || client.auth.currentUser?.isAnonymous == true) {
        throw StateError('Sign in to make translated WAVE Calls.');
      }

      // Initialize exactly one native 24 kHz AudioTrack before first Gemini
      // output. It remains alive until this call ends; no per-chunk player restarts.
      await _speaker.start(prebufferMs: 120);
      await Helper.setSpeakerphoneOn(_speakerphone);
      final endpoint = Uri.parse(_mediaUrl);
      final path = endpoint.path.endsWith('/') ?
          endpoint.path.substring(0, endpoint.path.length - 1) :
          endpoint.path;
      final channel = WebSocketChannel.connect(
          endpoint.replace(path: '$path/$callId'));
      _channel = channel;
      await channel.ready.timeout(const Duration(seconds: 12));
      if (_closed) return;
      _socketSub = channel.stream.listen(
        _onPacket,
        onDone: () {
          if (!_closed) onEnded('Translated call disconnected');
        },
        onError: (Object _) {
          if (!_closed) onEnded('Translated call gateway connection failed');
        },
      );
      channel.sink.add(jsonEncode({
        'type': 'join',
        'access_token': session.accessToken,
      }));
      onStatus('Connecting to translation service…');
    } catch (_) {
      await close();
      rethrow;
    }
  }

  void _onPacket(dynamic message) {
    if (_closed || message is! String || message.length > 280000) return;
    try {
      final decoded = jsonDecode(message);
      if (decoded is! Map<String, dynamic>) return;
      final type = decoded['type'];
      if (type == 'waiting') {
        onStatus('Waiting for the other user…');
      } else if (type == 'peer_ready') {
        final value = decoded['remaining_seconds'];
        if (value is num) onMinutes(value.toInt());
        _mediaReady = true;
        _firstAudioSeen = false;
        _captionTtsFallback = false;
        _lastAudioAt = null;
        _lastCaptionAt = null;
        _firstAudioWatchdog?.cancel();
        _connectionAudioHealthTimer?.cancel();
        _midStreamAudioWatchdog?.cancel();
        _captionSpeech.reset();
        _connectionAudioHealthTimer = Timer(const Duration(seconds: 5), () {
          _connectionAudioHealthTimer = null;
          if (!_closed && !_firstAudioSeen && _lastCaptionAt == null) {
            _audioHealthDegraded = true;
            onStatus('Connected, but no translated voice has arrived yet. Check microphone and network.');
          }
        });
        _pendingFallbackCaption.clear();
        onStatus('Connected · Live translated voice');
        unawaited(_startMic().catchError((Object _) {
          if (!_closed) onEnded('Microphone permission or capture failed');
        }));
      } else if (type == 'minutes') {
        final value = decoded['remaining_seconds'];
        if (value is num) onMinutes(value.toInt());
      } else if (type == 'caption') {
        final value = decoded['delta'];
        if (value is String && value.isNotEmpty) {
          final language = decoded['language']?.toString();
          if (language == 'ta' || language == 'en' || language == 'si') {
            _captionLanguage = language!;
          }
          _lastCaptionAt = DateTime.now();
          if (!_firstAudioSeen || _captionTtsFallback) {
            _captionSpeech.addDelta(value);
          } else {
            _pendingFallbackCaption.write(value);
          }
          onCaption(value);
          if (!_firstAudioSeen && !_captionTtsFallback) {
            _firstAudioWatchdog ??= Timer(const Duration(milliseconds: 1800), () {
              _firstAudioWatchdog = null;
              if (!_closed && !_firstAudioSeen && _lastCaptionAt != null) {
                _activateCaptionTtsFallback('first translated PCM did not arrive');
              }
            });
          }
          if (_captionTtsFallback) _scheduleCaptionTts();
          if (_firstAudioSeen) _armMidStreamAudioWatchdog();
        }
      } else if (type == 'caption_end') {
        onCaptionComplete();
        if (_captionTtsFallback) _scheduleCaptionTts();
      } else if (type == 'translated_pcm') {
        final pcm64 = decoded['pcm16_base64'];
        if (!_mediaReady || decoded['sample_rate_hz'] != 24000 ||
            pcm64 is! String || pcm64.length > 1800) return;
        final bytes = base64Decode(pcm64);
        if (bytes.isEmpty || bytes.length.isOdd || bytes.length > 960) return;
        if (!_firstAudioSeen) _captionSpeech.reset();
        _pendingFallbackCaption.clear();
        _firstAudioSeen = true;
        _lastAudioAt = DateTime.now();
        if (_audioHealthDegraded) {
          _audioHealthDegraded = false;
          onStatus('Translated voice restored.');
        }
        _firstAudioWatchdog?.cancel();
        _firstAudioWatchdog = null;
        _connectionAudioHealthTimer?.cancel();
        _connectionAudioHealthTimer = null;
        _armMidStreamAudioWatchdog();
        if (_captionTtsFallback) return;
        final sequence = decoded['sequence'];
        if (sequence is int) {
          if (_lastOutputSequence != null && sequence != _lastOutputSequence! + 1) {
            _outputSequenceGaps += (sequence - _lastOutputSequence! - 1).abs();
          }
          _lastOutputSequence = sequence;
        }
        if (!_voiceQueue.tryAdd(bytes)) {
          // Hold the current frame and pause the socket subscription. The
          // low-water callback queues this exact frame before resuming input.
          if (_deferredPcm != null) {
            onEnded('Translated audio receive queue exceeded its safe duration.');
            return;
          }
          _deferredPcm = bytes;
          _socketSub?.pause();
        }
      } else if (type == 'error' || type == 'ended') {
        final detail = decoded['message']?.toString() ??
            'Translation service unavailable';
        onEnded(detail.length > 130 ? detail.substring(0, 130) : detail);
      }
    } on FormatException {
      // Reject malformed provider frames.
    }
  }

  void _armMidStreamAudioWatchdog() {
    if (_closed || !_firstAudioSeen || _captionTtsFallback) return;
    _midStreamAudioWatchdog ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (_closed || _captionTtsFallback) {
        _midStreamAudioWatchdog?.cancel();
        _midStreamAudioWatchdog = null;
        return;
      }
      final audioAt = _lastAudioAt;
      final captionAt = _lastCaptionAt;
      if (audioAt == null || captionAt == null) return;
      if (DateTime.now().difference(audioAt) >= const Duration(seconds: 3) &&
          DateTime.now().difference(captionAt) <= const Duration(seconds: 2)) {
        _midStreamAudioWatchdog?.cancel();
        _midStreamAudioWatchdog = null;
        _activateCaptionTtsFallback('mid-call translated PCM starvation');
      }
    });
  }

  void _activateCaptionTtsFallback(String reason) {
    if (_closed || _captionTtsFallback) return;
    _captionTtsFallback = true;
    final pending = _pendingFallbackCaption.toString().trim();
    _pendingFallbackCaption.clear();
    if (pending.isNotEmpty) _captionSpeech.addSnapshot(pending);
    _firstAudioWatchdog?.cancel();
    _connectionAudioHealthTimer?.cancel();
    _midStreamAudioWatchdog?.cancel();
    _firstAudioWatchdog = null;
    _connectionAudioHealthTimer = null;
    _midStreamAudioWatchdog = null;
    onStatus('Translated voice is interrupted; using this phone’s local voice fallback.');
    unawaited(_speaker.stop());
    _scheduleCaptionTts();
    if (kDebugMode) debugPrint('WAVE_CALL_AUDIO_FALLBACK reason=$reason');
  }

  String _ttsLocale(String code) => switch (code) {
    'ta' => 'ta-IN',
    'en' => 'en-US',
    'si' => 'si-LK',
    _ => 'en-US',
  };

  Future<bool> _prepareCaptionTts() async {
    if (_captionTtsReady) return true;
    try {
      final locale = _ttsLocale(_captionLanguage);
      final dynamic available = await _captionTts.isLanguageAvailable(locale);
      if (available != true && available != 1) throw StateError('TTS language unavailable');
      await _captionTts.setLanguage(locale);
      await _captionTts.setSpeechRate(.48);
      await _captionTts.awaitSpeakCompletion(true);
      _captionTtsReady = true;
      return true;
    } catch (_) {
      onStatus('Translated voice and local text-to-speech are unavailable on this device.');
      return false;
    }
  }

  void _scheduleCaptionTts() {
    if (!_captionTtsFallback || _closed) return;
    _captionSpeechTail = _captionSpeechTail.then((_) async {
      if (_closed || !_captionTtsFallback) return;
      final text = _captionSpeech.takePending();
      if (text.isEmpty || !await _prepareCaptionTts()) return;
      try { await _captionTts.speak(text); } catch (_) {
        onStatus('Local translated voice fallback could not play. Captions remain available.');
      }
    });
  }

  void _onVoiceQueueLowWater() {
    if (_closed) return;
    final deferred = _deferredPcm;
    if (deferred == null) return;
    if (_voiceQueue.tryAdd(deferred)) {
      _deferredPcm = null;
      _socketSub?.resume();
    }
  }

  void _onNativeAudioEvent(Map<String, dynamic> event) {
    if (!_closed && kDebugMode) {
      final type = event['type'];
      if (type == 'first_audio_presented') {
        debugPrint(
          'WAVE_CALL_AUDIO_METRIC '
          'first_packet_to_playback_ms=${event['first_packet_to_playback_ms']} '
          'measurement=${event['measurement']} '
          'native_peak_queue_ms=${event['peak_pending_audio_ms']} '
          'underrun_count=${event['underrun_count']}',
        );
      } else if (type == 'audio_route_changed') {
        debugPrint('WAVE_CALL_AUDIO_METRIC output_route_changed=${event['route_fingerprint']}');
      } else if (type == 'queue_underrun') {
        debugPrint(
          'WAVE_CALL_AUDIO_METRIC native_queue_underrun_count='
          '${event['underrun_count']} '
          'pending_audio_ms=${event['pending_audio_ms']}',
        );
      } else if (type == 'playback_error') {
        debugPrint('WAVE_CALL_AUDIO_METRIC playback_error=${event['error_type']}');
      }
    }
  }

  Future<void> _startMic() async {
    if (_closed || !_mediaReady || _micSub != null) return;
    if (!await _microphone.requestPermission()) {
      throw StateError('Microphone permission required');
    }
    final input = await _microphone.startPcm16();
    if (_closed) return;
    _micSub = input.listen((pcm) {
      if (_closed || !_mediaReady || _muted || pcm.isEmpty) return;
      // Record can deliver arbitrary callback sizes. Packetize the continuous
      // 16 kHz mono PCM stream into 20 ms / 640-byte frames without sentence timers.
      for (final frame in _micFrames.add(pcm)) {
        _channel?.sink.add(jsonEncode({
          'type': 'audio',
          'sequence': _micSequence++,
          'pcm16_base64': base64Encode(frame),
        }));
        _clientMicFrames++;
      }
    }, onError: (Object _) {
      if (!_closed) onEnded('Microphone capture stopped');
    });
  }

  void setMuted(bool yes) {
    if (yes) _micFrames.reset();
    _muted = yes;
  }

  Future<void> setSpeaker(bool yes) async {
    await Helper.setSpeakerphoneOn(yes);
    _speakerphone = yes;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _mediaReady = false;
    _firstAudioWatchdog?.cancel();
    _connectionAudioHealthTimer?.cancel();
    _midStreamAudioWatchdog?.cancel();
    _deferredPcm = null;
    _voiceQueue.close();
    final mic = _micSub;
    _micSub = null;
    await mic?.cancel();
    await _socketSub?.cancel();
    try { await _channel?.sink.close(); } catch (_) {}
    _channel = null;
    try { await _microphone.stop(); } catch (_) {}
    await _microphone.dispose();
    try { await _speaker.stop(); } catch (_) {}
    try { await _captionTts.stop(); } catch (_) {}
    await _captionSpeechTail;
    await _voiceQueue.waitUntilIdle();
    await _speaker.dispose();
    if (kDebugMode) {
      debugPrint(
        'WAVE_CALL_AUDIO_METRIC client_mic_frames=$_clientMicFrames '
        'client_output_sequence_gaps=$_outputSequenceGaps '
        'dart_peak_queue_ms=${_voiceQueue.peakPendingDurationMs} '
        'native_peak_queue_ms=${_speaker.peakNativePendingMs} '
        'native_underrun_count=${_speaker.nativeUnderrunCount} '
        'first_packet_to_playback_ms=${_speaker.firstPacketToPlaybackMs}',
      );
    }
  }
}
