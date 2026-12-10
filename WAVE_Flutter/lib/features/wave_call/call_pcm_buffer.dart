import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

/// Accumulates arbitrary microphone plugin buffers into exact 20 ms PCM16
/// mono frames at 16 kHz (640 bytes). Incomplete trailing samples are retained
/// until the next input callback; they are never padded or reordered.
class Pcm16FrameAccumulator {
  Pcm16FrameAccumulator({this.frameBytes = 640}) {
    if (frameBytes <= 0 || frameBytes.isOdd) {
      throw ArgumentError.value(frameBytes, 'frameBytes');
    }
  }

  final int frameBytes;
  Uint8List _tail = Uint8List(0);

  int get pendingBytes => _tail.length;

  List<Uint8List> add(Uint8List input) {
    if (input.isEmpty) return const [];
    final merged = Uint8List(_tail.length + input.length)
      ..setRange(0, _tail.length, _tail)
      ..setRange(_tail.length, _tail.length + input.length, input);
    final frames = <Uint8List>[];
    var offset = 0;
    while (offset + frameBytes <= merged.length) {
      frames.add(Uint8List.fromList(
        Uint8List.sublistView(merged, offset, offset + frameBytes),
      ));
      offset += frameBytes;
    }
    _tail = Uint8List.fromList(Uint8List.sublistView(merged, offset));
    return frames;
  }

  void reset() => _tail = Uint8List(0);
}

/// Serial, duration-bounded PCM queue. It counts both queued and in-flight
/// bytes, preserves frame order, and lets the WebSocket subscription pause
/// when the consumer cannot keep up instead of growing an unbounded Future
/// chain or silently dropping speech.
class DurationLimitedPcmQueue {
  DurationLimitedPcmQueue({
    required this.consume,
    this.sampleRateHz = 24000,
    this.maxPendingMs = 320,
    this.lowWaterMs = 120,
    this.onLowWater,
    this.onError,
  }) {
    if (sampleRateHz <= 0 || maxPendingMs <= 0 ||
        lowWaterMs < 0 || lowWaterMs >= maxPendingMs) {
      throw ArgumentError('Invalid duration-limited PCM queue settings');
    }
  }

  final Future<void> Function(Uint8List pcm) consume;
  final int sampleRateHz;
  final int maxPendingMs;
  final int lowWaterMs;
  final void Function()? onLowWater;
  final void Function(Object error)? onError;

  final Queue<Uint8List> _queue = Queue<Uint8List>();
  int _queuedBytes = 0;
  int _inFlightBytes = 0;
  int _peakPendingBytes = 0;
  bool _running = false;
  bool _closed = false;
  Completer<void>? _idle;

  int get _bytesPerSecond => sampleRateHz * 2; // mono PCM16
  int get _pendingBytes => _queuedBytes + _inFlightBytes;
  int get pendingDurationMs =>
      (_pendingBytes * 1000 / _bytesPerSecond).ceil();
  int get peakPendingDurationMs =>
      (_peakPendingBytes * 1000 / _bytesPerSecond).ceil();
  bool get isClosed => _closed;

  bool tryAdd(Uint8List pcm) {
    if (_closed || pcm.isEmpty || pcm.length.isOdd) return false;
    if (_pendingBytes + pcm.length > _bytesPerSecond * maxPendingMs ~/ 1000) {
      return false;
    }
    final copy = Uint8List.fromList(pcm);
    _queue.addLast(copy);
    _queuedBytes += copy.length;
    if (_pendingBytes > _peakPendingBytes) _peakPendingBytes = _pendingBytes;
    _startPump();
    return true;
  }

  void _startPump() {
    if (_running || _closed) return;
    _running = true;
    _idle = Completer<void>();
    unawaited(_drain());
  }

  Future<void> _drain() async {
    try {
      while (!_closed && _queue.isNotEmpty) {
        final pcm = _queue.removeFirst();
        _queuedBytes -= pcm.length;
        _inFlightBytes += pcm.length;
        try {
          await consume(pcm);
        } catch (error) {
          _inFlightBytes -= pcm.length;
          _closed = true;
          _queue.clear();
          _queuedBytes = 0;
          onError?.call(error);
          break;
        }
        _inFlightBytes -= pcm.length;
        if (pendingDurationMs <= lowWaterMs) onLowWater?.call();
      }
    } finally {
      _running = false;
      final idle = _idle;
      _idle = null;
      if (idle != null && !idle.isCompleted) idle.complete();
      if (!_closed && _queue.isNotEmpty) _startPump();
    }
  }

  Future<void> waitUntilIdle() async {
    final pending = _idle?.future;
    if (pending != null) await pending;
  }

  void close() {
    _closed = true;
    _queue.clear();
    _queuedBytes = 0;
  }
}
