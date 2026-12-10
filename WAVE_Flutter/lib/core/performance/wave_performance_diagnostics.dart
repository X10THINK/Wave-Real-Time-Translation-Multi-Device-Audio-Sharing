import 'dart:developer' as developer;

import 'package:flutter/scheduler.dart';

/// Opt-in startup and frame diagnostics for repeatable release/profile testing.
/// Enable with --dart-define=WAVE_PERF_DIAGNOSTICS=true.
abstract final class WavePerformanceDiagnostics {
  static const bool enabled = bool.fromEnvironment(
    'WAVE_PERF_DIAGNOSTICS',
    defaultValue: false,
  );

  static final Stopwatch _startup = Stopwatch();
  static bool _installed = false;
  static bool _firstFrameRecorded = false;
  static int _frames = 0;
  static int _jankyFrames = 0;
  static int _slowBuildFrames = 0;
  static int _slowRasterFrames = 0;
  static int _lastLoggedFrame = 0;

  static void install() {
    if (!enabled || _installed) return;
    _installed = true;
    _startup.start();
    SchedulerBinding.instance.addTimingsCallback(_recordFrames);
  }

  static void _recordFirstRasterizedFrame() {
    if (_firstFrameRecorded) return;
    _firstFrameRecorded = true;
    _startup.stop();
    developer.log(
      'first_rasterized_frame_ms=${_startup.elapsedMilliseconds}',
      name: 'WAVE.performance',
    );
  }

  static void _recordFrames(List<FrameTiming> timings) {
    if (!enabled) return;
    if (timings.isNotEmpty) _recordFirstRasterizedFrame();
    for (final timing in timings) {
      _frames++;
      if (timing.totalSpan.inMicroseconds > 16667) _jankyFrames++;
      if (timing.buildDuration.inMicroseconds > 16000) _slowBuildFrames++;
      if (timing.rasterDuration.inMicroseconds > 16000) _slowRasterFrames++;
    }
    // Emit bounded periodic summaries rather than logging every frame.
    if (_frames - _lastLoggedFrame >= 120) {
      _lastLoggedFrame = _frames;
      developer.log(
        'frames=$_frames janky=$_jankyFrames '
        'slow_build=$_slowBuildFrames slow_raster=$_slowRasterFrames',
        name: 'WAVE.performance',
      );
    }
  }

  static Map<String, int> snapshot() => <String, int>{
    'frames': _frames,
    'jankyFrames': _jankyFrames,
    'slowBuildFrames': _slowBuildFrames,
    'slowRasterFrames': _slowRasterFrames,
    'firstFrameMs': _firstFrameRecorded ? _startup.elapsedMilliseconds : -1,
  };
}
