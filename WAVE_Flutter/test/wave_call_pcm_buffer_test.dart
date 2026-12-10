import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:wave_flutter/features/wave_call/call_pcm_buffer.dart';

void main() {
  group('Pcm16FrameAccumulator', () {
    test('assembles exact 20 ms microphone frames across arbitrary callbacks', () {
      final packetizer = Pcm16FrameAccumulator(frameBytes: 640);
      final first = packetizer.add(Uint8List(301)..fillRange(0, 301, 1));
      expect(first, isEmpty);
      expect(packetizer.pendingBytes, 301);

      final second = packetizer.add(Uint8List(979)..fillRange(0, 979, 2));
      expect(second, hasLength(2));
      expect(second.every((frame) => frame.length == 640), isTrue);
      expect(second.first.first, 1);
      expect(second.first.last, 2);
      expect(packetizer.pendingBytes, 0);
    });
  });

  group('DurationLimitedPcmQueue', () {
    test('bounds queued plus in-flight audio and preserves PCM order', () async {
      final gate = Completer<void>();
      final consumed = <int>[];
      final queue = DurationLimitedPcmQueue(
        sampleRateHz: 24000,
        maxPendingMs: 60,
        lowWaterMs: 20,
        consume: (pcm) async {
          consumed.add(pcm.first);
          if (consumed.length == 1) await gate.future;
        },
      );
      Uint8List frame(int value) => Uint8List(960)..fillRange(0, 960, value);

      expect(queue.tryAdd(frame(1)), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(queue.tryAdd(frame(2)), isTrue);
      expect(queue.tryAdd(frame(3)), isTrue);
      expect(queue.pendingDurationMs, 60);
      expect(queue.peakPendingDurationMs, 60);
      expect(queue.tryAdd(frame(4)), isFalse);

      gate.complete();
      await queue.waitUntilIdle();
      expect(consumed, [1, 2, 3]);
      expect(queue.pendingDurationMs, 0);
      queue.close();
    });

    test('closed queue rejects further audio', () {
      final queue = DurationLimitedPcmQueue(
        consume: (_) async {},
      );
      queue.close();
      expect(queue.tryAdd(Uint8List(960)), isFalse);
    });
  });
}
