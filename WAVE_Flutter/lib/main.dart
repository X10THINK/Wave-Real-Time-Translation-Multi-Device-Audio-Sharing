import 'package:flutter/material.dart';
import 'app.dart';
import 'core/performance/wave_performance_diagnostics.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  WavePerformanceDiagnostics.install();
  runApp(const WaveApp());
}
