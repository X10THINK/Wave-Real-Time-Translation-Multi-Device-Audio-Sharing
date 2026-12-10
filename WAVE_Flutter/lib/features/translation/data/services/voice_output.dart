import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:audio_stream_player/audio_stream_player.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../../domain/entities/translation_models.dart';
import '../../domain/services/adaptive_startup_buffer.dart';

abstract class TranslatedVoiceOutput {
  Future<void> play(TranslationSegment segment, TranslationLanguage language);
  Future<void> stop();
  Future<void> dispose();
}

/// Optional 24kHz mono PCM16 playback stream for Realtime Translation.
/// Device-local TTS fallback for providers that return translated captions
/// but intentionally do not return server-generated audio.
abstract class LocalTextVoiceOutput {
  Future<void> speakText(String text, TranslationLanguage language);
}

abstract class LiveTranslatedVoiceOutput {
  Future<void> startLive();
  Future<void> pushLive(Uint8List pcm16);
  Future<void> stopLive();
}

/// Explicit categories for failures in the Android PCM streaming pipeline.
/// Never attach raw exception messages, samples, transcripts, or credentials.
enum LivePcmFailureStage {
  initialization,
  bufferQuery,
  excessiveBacklog,
  feed,
  playbackStart,
}

class LivePcmPlaybackFailure implements Exception {
  const LivePcmPlaybackFailure(this.stage, {this.bufferedMs});

  final LivePcmFailureStage stage;
  final int? bufferedMs;
}

/// Native PCM playback events. 'Playback accepted' is NOT proof that
/// sound has reached the speaker; AudioTrack hardware delay is unmeasured.
enum LiveVoiceEvent { playbackAccepted, underrun, playbackFailed }

abstract class LiveVoiceEventSource {
  Stream<LiveVoiceEvent> get liveVoiceEvents;
}

/// Debug info about the startup buffer; dynamically adjustable only between
/// live streams, never by interrupting speech already playing.
abstract class LiveVoiceBufferInfo {
  bool get adaptiveStartupEnabled;
  int get currentStartupBufferMs;
  int get lastBufferedMs;
  int get peakBufferedMs;
  String get nativePlaybackState;
}

class DeviceTranslatedVoiceOutput
    implements
        TranslatedVoiceOutput,
        LocalTextVoiceOutput,
        LiveTranslatedVoiceOutput,
        LiveVoiceEventSource,
        LiveVoiceBufferInfo {
  final FlutterTts _tts = FlutterTts();
  final AudioPlayer _player = AudioPlayer();
  final StreamController<LiveVoiceEvent> _events =
      StreamController<LiveVoiceEvent>.broadcast();

  @override
  Stream<LiveVoiceEvent> get liveVoiceEvents => _events.stream;

  AudioStreamPlayer? _live;
  StreamSubscription<void>? _liveUnderrunSubscription;
  StreamSubscription<dynamic>? _liveStateSubscription;
  String _nativePlaybackState = 'not-created';
  int _lastBufferedMs = 0;
  int _peakBufferedMs = 0;
  int _bufferSamples = 0;
  final Stopwatch _bufferClock = Stopwatch()..start();
  int _lastBufferQueryMs = 0;

  @override
  int get lastBufferedMs => _lastBufferedMs;
  @override
  int get peakBufferedMs => _peakBufferedMs;
  @override
  String get nativePlaybackState => _nativePlaybackState;
  Timer? _liveStartupTimer;
  bool _livePlaybackStarted = false;
  int _liveUnderrunCount = 0;
  Future<void> _localTtsTail = Future<void>.value();
  int _localTtsGeneration = 0;

  // Client-side jitter protection. 24kHz mono PCM16, input from an already
  // authenticated realtime gateway. Start after some audio is buffered.
  // Override with a dart-define to A/B test the latency/quality trade-off.
  static const int _requestedPrebufferMs = int.fromEnvironment(
    'BT_LIVE_VOICE_PREBUFFER_MS',
    defaultValue: 140,
  );
  static const int _requestedMaxWaitMs = int.fromEnvironment(
    'BT_LIVE_VOICE_MAX_WAIT_MS',
    defaultValue: 350,
  );
  static const bool _adaptiveEnabled = bool.fromEnvironment(
    'BT_LIVE_VOICE_ADAPTIVE_STARTUP',
    defaultValue: true,
  );
  late final AdaptiveStartupBuffer _startupPolicy = AdaptiveStartupBuffer(
    initialMs: _requestedPrebufferMs.clamp(80, 400).toInt(),
    enabled: _adaptiveEnabled,
    minimumMs: 80,
    maximumMs: 400,
    increaseMs: 60,
    decreaseMs: 20,
    minimumCleanChunks: 20,
  );

  @override
  bool get adaptiveStartupEnabled => _adaptiveEnabled;

  @override
  int get currentStartupBufferMs => _startupPolicy.targetMs;
  static final Duration _maximumStartupWait = Duration(
    milliseconds: _requestedMaxWaitMs.clamp(200, 800).toInt(),
  );

  @visibleForTesting
  int get liveUnderrunCount => _liveUnderrunCount;

  @override
  Future<void> play(
    TranslationSegment segment,
    TranslationLanguage language,
  ) async {
    await stop();
    if (segment.isMock) {
      // Device synthesizer reading a local/mock segment.
      await speakText(segment.translated, language);
      return;
    }
    final bytes = segment.voiceBytes;
    if (bytes == null || bytes.isEmpty) {
      throw StateError('Gateway supplied no generated translated audio.');
    }
    if (segment.audioMimeType != 'audio/wav' &&
        segment.audioMimeType != 'audio/mpeg') {
      throw StateError('Unsupported gateway audio format.');
    }
    // Voice capture is still active. Request Android media/speaker routing
    // rather than relying on the current recorder or communication route.
    await _player.setAudioContext(
      AudioContext(
        android: const AudioContextAndroid(
          isSpeakerphoneOn: true,
          audioMode: AndroidAudioMode.normal,
          usageType: AndroidUsageType.media,
          contentType: AndroidContentType.speech,
          audioFocus: AndroidAudioFocus.gain,
        ),
      ),
    );
    await _player.setVolume(1.0);
    await _player.play(BytesSource(bytes));
  }

  @override
  Future<void> speakText(String text, TranslationLanguage language) {
    final clean = text.trim();
    if (clean.isEmpty) return Future<void>.value();
    final generation = _localTtsGeneration;
    final queued = _localTtsTail.catchError((_) {}).then((_) async {
      if (generation != _localTtsGeneration) return;
      await _tts.setLanguage(language.ttsLocale);
      await _tts.setSpeechRate(0.47);
      await _tts.awaitSpeakCompletion(true);
      if (generation != _localTtsGeneration) return;
      await _tts.speak(clean);
    });
    _localTtsTail = queued.catchError((_) {});
    return queued;
  }

  @override
  Future<void> startLive() async {
    if (_live != null) return;
    final live = await AudioStreamPlayer.create(
      sampleRate: 24000,
      channels: 1,
      format: PcmFormat.s16le,
    );
    _live = live;
    _startupPolicy.beginStream();
    _nativePlaybackState = 'created';
    _lastBufferedMs = 0;
    _peakBufferedMs = 0;
    _bufferSamples = 0;
    _lastBufferQueryMs = 0;
    _liveStateSubscription = live.onStateChanged.listen((state) {
      if (_live != live) return;
      _nativePlaybackState = state.name;
      if (kDebugMode) {
        debugPrint('BT_SHARE_PCM native_state=${state.name}');
      }
    });
    _livePlaybackStarted = false;
    _liveUnderrunCount = 0;
    _liveUnderrunSubscription = live.onUnderrun.listen((_) {
      if (_live != live) return;
      _liveUnderrunCount++;
      _startupPolicy.recordUnderrun();
      if (!_events.isClosed) _events.add(LiveVoiceEvent.underrun);
      if (kDebugMode) {
        // No microphone content, translations, identifiers or tokens logged.
        debugPrint('BT SHARE realtime audio underrun: #$_liveUnderrunCount');
      }
    });
    // Playback does NOT begin here: wait for a small PCM jitter buffer.
  }

  Future<void> _beginLivePlayback(AudioStreamPlayer live) async {
    if (_live != live || _livePlaybackStarted) return;
    _liveStartupTimer?.cancel();
    _liveStartupTimer = null;
    _livePlaybackStarted = true;
    try {
      await live.play();
      if (_live == live && !_events.isClosed) {
        _events.add(LiveVoiceEvent.playbackAccepted);
      }
    } on Object {
      _livePlaybackStarted = false;
      if (!_events.isClosed) _events.add(LiveVoiceEvent.playbackFailed);
      // A failed AudioStreamPlayer must not remain assigned. Otherwise the
      // next PCM packet sees a non-null player and skips native re-creation.
      try {
        await stopLive();
      } on Object {
        // Preserve the original playback-start failure.
      }
      rethrow;
    }
  }

  void _recordBufferedDuration(Duration buffered) {
    _lastBufferedMs = buffered.inMilliseconds;
    if (_lastBufferedMs > _peakBufferedMs) {
      _peakBufferedMs = _lastBufferedMs;
    }
    _bufferSamples++;
    if (kDebugMode && _bufferSamples % 40 == 0) {
      debugPrint(
        'BT_SHARE_PCM buffer_ms=$_lastBufferedMs '
        'peak_ms=$_peakBufferedMs native_state=$_nativePlaybackState',
      );
    }
  }

  Future<void> _stopForBacklog(Duration buffered) async {
    _startupPolicy.discardStream();
    try {
      await stopLive();
    } on Object {
      // Preserve the backlog failure as the primary diagnostic.
    }
    throw LivePcmPlaybackFailure(
      LivePcmFailureStage.excessiveBacklog,
      bufferedMs: buffered.inMilliseconds,
    );
  }

  @override
  Future<void> pushLive(Uint8List pcm16) async {
    if (pcm16.isEmpty || pcm16.length.isOdd) {
      throw const LivePcmPlaybackFailure(LivePcmFailureStage.feed);
    }
    var stage = LivePcmFailureStage.initialization;
    int? lastBufferedMs;
    try {
      await startLive();
      final live = _live;
      if (live == null) return;

      // Once playback is running, query native backlog at most every 200 ms
      // (about once per five 40 ms packets), not twice for every packet.
      if (_livePlaybackStarted &&
          _bufferClock.elapsedMilliseconds - _lastBufferQueryMs >= 200) {
        stage = LivePcmFailureStage.bufferQuery;
        final buffered = await live.bufferedDuration();
        if (_live != live) return;
        _lastBufferQueryMs = _bufferClock.elapsedMilliseconds;
        _recordBufferedDuration(buffered);
        lastBufferedMs = buffered.inMilliseconds;
        if (buffered > const Duration(milliseconds: 800)) {
          await _stopForBacklog(buffered);
        }
      }

      stage = LivePcmFailureStage.feed;
      await live.feed(pcm16);
      if (_live != live) return;
      _startupPolicy.recordChunk();
      if (_livePlaybackStarted) return;

      // During startup, one query after feeding is enough to decide when to
      // begin. This avoids a before+after platform-channel round trip per chunk.
      stage = LivePcmFailureStage.bufferQuery;
      final ready = await live.bufferedDuration();
      if (_live != live || _livePlaybackStarted) return;
      _lastBufferQueryMs = _bufferClock.elapsedMilliseconds;
      _recordBufferedDuration(ready);
      lastBufferedMs = ready.inMilliseconds;
      if (ready > const Duration(milliseconds: 800)) {
        await _stopForBacklog(ready);
      }
      if (ready >= Duration(milliseconds: _startupPolicy.targetMs)) {
        stage = LivePcmFailureStage.playbackStart;
        await _beginLivePlayback(live);
      } else {
        _liveStartupTimer ??= Timer(_maximumStartupWait, () {
          _liveStartupTimer = null;
          if (_live == live && !_livePlaybackStarted) {
            unawaited(
              _beginLivePlayback(live).catchError((Object error) {
                if (kDebugMode) {
                  debugPrint(
                    'BT_SHARE_PCM stage=playbackStart '
                    'failure_type=${error.runtimeType}',
                  );
                }
              }),
            );
          }
        });
      }
    } on LivePcmPlaybackFailure {
      rethrow;
    } on Object {
      // Feed/buffer-query failures can leave a stale native player assigned.
      // Tear it down before surfacing the stage so the caller can retry once.
      try {
        await stopLive();
      } on Object {
        // Do not replace the original PCM failure with a cleanup error.
      }
      throw LivePcmPlaybackFailure(stage, bufferedMs: lastBufferedMs);
    }
  }

  @override
  Future<void> stopLive() async {
    _liveStartupTimer?.cancel();
    _liveStartupTimer = null;
    _livePlaybackStarted = false;
    final live = _live;
    _live = null;
    _nativePlaybackState = 'stopped';
    if (live != null) _startupPolicy.finishStream();
    await _liveStateSubscription?.cancel();
    _liveStateSubscription = null;
    await _liveUnderrunSubscription?.cancel();
    _liveUnderrunSubscription = null;
    if (live != null) {
      try {
        await live.stop();
      } on Object {
        // Dispose is still required even when the native stop call fails.
      }
      try {
        await live.dispose();
      } on Object {
        // Keep shutdown idempotent; the next stream creates a fresh player.
      }
    }
  }

  @override
  Future<void> stop() async {
    _localTtsGeneration++;
    await stopLive();
    await _tts.stop();
    await _player.stop();
  }

  @override
  Future<void> dispose() async {
    await stop();
    await _player.dispose();
    await _events.close();
  }
}
