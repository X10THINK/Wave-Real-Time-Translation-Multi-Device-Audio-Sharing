import 'dart:async';

import 'package:flutter/services.dart';

/// One Android AudioTrack instance for the lifetime of a translated WAVE call.
/// This channel carries only translated 24 kHz PCM; Audio Share LAN/Mesh
/// transport is intentionally not involved.
class CallTranslatedAudioOutput {
  CallTranslatedAudioOutput({required this.onEvent});

  static const MethodChannel _methods =
      MethodChannel('wave.call/translated_audio');
  static const EventChannel _events =
      EventChannel('wave.call/translated_audio/events');

  final void Function(Map<String, dynamic> event) onEvent;
  StreamSubscription<dynamic>? _eventSubscription;
  bool _started = false;
  bool _stopping = false;
  int _lastNativePendingMs = 0;
  int _peakNativePendingMs = 0;
  int _nativeUnderrunCount = 0;
  int? _firstPacketToPlaybackMs;

  bool get isStarted => _started;
  int get nativePendingMs => _lastNativePendingMs;
  int get peakNativePendingMs => _peakNativePendingMs;
  int get nativeUnderrunCount => _nativeUnderrunCount;
  int? get firstPacketToPlaybackMs => _firstPacketToPlaybackMs;

  Future<void> start({int prebufferMs = 120}) async {
    if (_started) return;
    if (prebufferMs < 120 || prebufferMs > 160) {
      throw ArgumentError.value(prebufferMs, 'prebufferMs');
    }
    _eventSubscription ??= _events.receiveBroadcastStream().listen(
      _handleEvent,
      onError: (Object _) {
        // Metrics are diagnostic only; event-channel failure must not interrupt
        // the translated audio transport itself.
      },
    );
    try {
      final result = await _methods.invokeMapMethod<String, dynamic>(
        'start',
        <String, Object>{
          'sampleRateHz': 24000,
          'prebufferMs': prebufferMs,
          'maxPendingMs': 320,
        },
      );
      _started = true;
      _stopping = false;
      _applyMetrics(result);
    } catch (_) {
      await _eventSubscription?.cancel();
      _eventSubscription = null;
      rethrow;
    }
  }

  Future<void> pushLive(Uint8List pcm16) async {
    if (!_started || _stopping) {
      throw StateError('Translated call audio player is not running.');
    }
    if (pcm16.isEmpty || pcm16.length.isOdd || pcm16.length > 960) {
      throw ArgumentError('Call output must be 20 ms or less of PCM16 mono.');
    }
    final retry = Stopwatch()..start();
    while (_started && !_stopping && retry.elapsed < const Duration(seconds: 3)) {
      try {
        final result = await _methods.invokeMapMethod<String, dynamic>(
          'write',
          <String, Object>{'pcm': pcm16},
        );
        _applyMetrics(result);
        return;
      } on PlatformException catch (error) {
        if (error.code != 'QUEUE_FULL') rethrow;
        // Native queue is duration-bounded. Wait for its AudioTrack writer to
        // drain rather than dropping/reordering this PCM frame.
        final details = error.details;
        if (details is Map) {
          _applyMetrics(Map<String, dynamic>.from(details));
        }
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }
    throw TimeoutException('Translated call playback queue did not recover.');
  }

  void _handleEvent(dynamic value) {
    if (value is! Map) return;
    final event = Map<String, dynamic>.from(value);
    _applyMetrics(event);
    if (!_stopping) onEvent(event);
  }

  void _applyMetrics(Map<String, dynamic>? metrics) {
    if (metrics == null) return;
    final pending = metrics['pending_audio_ms'];
    final peak = metrics['peak_pending_audio_ms'];
    final underruns = metrics['underrun_count'];
    final firstPlayback = metrics['first_packet_to_playback_ms'];
    if (pending is num) _lastNativePendingMs = pending.toInt();
    if (peak is num && peak.toInt() > _peakNativePendingMs) {
      _peakNativePendingMs = peak.toInt();
    }
    if (underruns is num) _nativeUnderrunCount = underruns.toInt();
    if (firstPlayback is num) _firstPacketToPlaybackMs = firstPlayback.toInt();
  }

  Future<void> stop() async {
    if (!_started || _stopping) return;
    _stopping = true;
    try {
      final result = await _methods.invokeMapMethod<String, dynamic>('stop');
      _applyMetrics(result);
    } on MissingPluginException {
      // Native channel is Android-only; tolerate teardown in non-Android tests.
    } finally {
      _started = false;
      _stopping = false;
      await _eventSubscription?.cancel();
      _eventSubscription = null;
    }
  }

  Future<void> dispose() => stop();
}
